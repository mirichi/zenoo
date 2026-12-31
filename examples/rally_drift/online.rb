# frozen_string_literal: true

module RallyDrift
  # Cloudflare Workers 公開後に URL を記入してください（末尾のスラッシュ無し）。
  # 例: "https://rally-drift-api.xxxxx.workers.dev"
  # 空文字のままでも、ブラウザ URL に ?api=https://... を付けてテスト接続できます。
  ONLINE_API_URL = "https://rally-drift-api.sawara01.workers.dev/"

  ONLINE_CHUNK_SIZE      = 900
  ONLINE_MAX_NAME_LEN    = 12
  ONLINE_STORAGE_CLIENT  = "zenoo_rd_client_id"
  ONLINE_STORAGE_NAME    = "zenoo_rd_player_name"
  ONLINE_DEFAULT_NAME    = "DRIVER"

  class LeaderboardEntry
    def initialize(id, player_name, lap_frames, is_me)
      @id          = id.to_i
      @player_name = player_name.to_s
      @lap_frames  = lap_frames.to_i
      @is_me       = is_me ? true : false
    end

    def id; @id; end
    def player_name; @player_name; end
    def lap_frames; @lap_frames; end
    def is_me?; @is_me; end
  end

  class OnlineClient
    def initialize(api_url: ONLINE_API_URL)
      @wasm                = Zenoo::Native::Window.wasm?
      @api_base            = OnlineClient.trim_trailing_slash(api_url.to_s)
      @client_id           = ""
      @player_name         = ""

      @lb_state            = :idle # :idle, :loading, :done, :error
      @lb_course_key       = ""
      @lb_entries          = []
      @lb_total            = 0
      @lb_my_rank          = 0
      @lb_my_lap_frames    = 0
      @lb_error            = ""

      @gh_state            = :idle # :idle, :loading, :done, :error
      @gh_pending_entry    = nil
      @gh_pending_key      = ""
      @gh_error            = ""
      @downloaded_ghost    = nil # [entry, course_key, ghost_text]

      @up_state            = :idle # :idle, :loading, :done, :error
      @upload_notice_text  = ""
      @upload_notice_timer = 0
      @upload_notice_color = [105, 240, 148]

      if @wasm
        init_js_bridge
        resolved = Browser.eval_str("window.__rdNet.apiBase")
        @api_base = OnlineClient.trim_trailing_slash(resolved) unless resolved.empty?
        load_identity
      end
    end

    def wasm?; @wasm; end
    def enabled?; @wasm && !@api_base.empty?; end
    def api_base; @api_base; end
    def client_id; @client_id; end
    def player_name; @player_name; end
    def has_player_name?; !@player_name.empty?; end

    def display_name
      @player_name.empty? ? ONLINE_DEFAULT_NAME : @player_name
    end

    def lb_state; @lb_state; end
    def lb_course_key; @lb_course_key; end
    def lb_entries; @lb_entries; end
    def lb_total; @lb_total; end
    def lb_my_rank; @lb_my_rank; end
    def lb_my_lap_frames; @lb_my_lap_frames; end
    def lb_error; @lb_error; end

    def gh_state; @gh_state; end
    def gh_error; @gh_error; end

    def upload_notice_text; @upload_notice_text; end
    def upload_notice_timer; @upload_notice_timer; end
    def upload_notice_color; @upload_notice_color; end

    def self.trim_trailing_slash(url)
      s = url.to_s.strip
      while s.length > 0 && s[s.length - 1] == "/"
        s = s[0...(s.length - 1)]
      end
      s
    end

    def self.sanitize_name(raw)
      return "" if raw.nil?
      s = raw.to_s
      out = +""
      prev_space = true
      i = 0
      while i < s.length
        ch = s[i]
        ord = ch.ord
        if ord < 32 || ord == 127 || ch == "\t" || ch == "\r" || ch == "\n"
          unless prev_space
            out << " "
            prev_space = true
          end
        elsif ch == " "
          unless prev_space
            out << " "
            prev_space = true
          end
        else
          out << ch
          prev_space = false
        end
        i += 1
      end
      out = out.strip
      return out[0...ONLINE_MAX_NAME_LEN] if out.length > ONLINE_MAX_NAME_LEN
      out
    end

    def self.js_quote(str)
      s = str.to_s
      out = +'"'
      i = 0
      while i < s.length
        ch = s[i]
        if ch == "\\"
          out << "\\\\"
        elsif ch == '"'
          out << '\\"'
        elsif ch == "\n"
          out << "\\n"
        elsif ch == "\r"
          out << "\\r"
        elsif ch == "\t"
          out << "\\t"
        elsif ch.ord < 32 || ch.ord == 127
          # C文字列終端(\x00)や不正制御文字を生で出力しない
        else
          out << ch
        end
        i += 1
      end
      out << '"'
      out
    end

    def self.parse_leaderboard_meta(meta_line)
      return [0, 0, 0] if meta_line.nil? || meta_line.empty?
      parts = meta_line.split("\t")
      return [0, 0, 0] if parts.length < 4 || parts[0] != "META"
      [parts[1].to_i, parts[2].to_i, parts[3].to_i]
    end

    def self.parse_leaderboard_row(row_line)
      return nil if row_line.nil? || row_line.empty?
      parts = row_line.split("\t")
      return nil if parts.length < 4
      id = parts[0].to_i
      return nil if id <= 0
      name = sanitize_name(parts[1])
      name = ONLINE_DEFAULT_NAME if name.empty?
      lap_f = parts[2].to_i
      return nil if lap_f <= 0
      is_me = (parts[3].to_i == 1)
      LeaderboardEntry.new(id, name, lap_f, is_me)
    end

    def show_notice(text, color: [105, 240, 148], frames: 180)
      @upload_notice_text  = text.to_s
      @upload_notice_color = color
      @upload_notice_timer = frames.to_i
    end

    def set_player_name(raw_name)
      cleaned = OnlineClient.sanitize_name(raw_name)
      @player_name = cleaned
      Browser.storage_set(ONLINE_STORAGE_NAME, cleaned) if @wasm
      if @player_name.empty?
        show_notice("ONLINE UPLOAD: OFF", color: [175, 192, 212], frames: 150)
      else
        show_notice("UPLOAD ON: #{@player_name}", color: [120, 224, 255], frames: 150)
      end
      true
    end

    def request_leaderboard(course_key, force: false)
      ck = course_key.to_s
      unless enabled?
        @lb_course_key    = ck
        @lb_entries       = []
        @lb_total         = 0
        @lb_my_rank       = 0
        @lb_my_lap_frames = 0
        @lb_state         = :idle
        @lb_error         = ""
        return false
      end
      if !force && @lb_course_key == ck && (@lb_state == :loading || @lb_state == :done)
        return true
      end
      @lb_course_key    = ck
      @lb_entries       = []
      @lb_total         = 0
      @lb_my_rank       = 0
      @lb_my_lap_frames = 0
      @lb_error         = ""
      @lb_state         = :loading
      Browser.eval("window.__rdNet.fetchLb(#{OnlineClient.js_quote(ck)}, #{OnlineClient.js_quote(@client_id)})")
      true
    end

    def request_ghost(entry, course_key)
      return false unless enabled? && entry
      @gh_pending_entry = entry
      @gh_pending_key   = course_key.to_s
      @gh_error         = ""
      @gh_state         = :loading
      @downloaded_ghost = nil
      Browser.eval("window.__rdNet.fetchGh(#{entry.id.to_i})")
      true
    end

    def submit_record(course_key, lap_frames, ghost_text)
      return false unless enabled?
      return false unless has_player_name?
      return false if ghost_text.nil? || ghost_text.empty?
      return false if @up_state == :loading

      @up_state = :loading
      show_notice("UPLOADING...", color: [130, 215, 255], frames: 600)

      Browser.eval("window.__rdNet.upClear()")
      total_len = ghost_text.length
      off = 0
      while off < total_len
        chunk = ghost_text[off, ONLINE_CHUNK_SIZE]
        Browser.eval("window.__rdNet.upAppend(#{OnlineClient.js_quote(chunk)})")
        off += ONLINE_CHUNK_SIZE
      end

      Browser.eval(
        "window.__rdNet.upSend(" \
        "#{OnlineClient.js_quote(course_key.to_s)}, " \
        "#{OnlineClient.js_quote(@client_id)}, " \
        "#{OnlineClient.js_quote(display_name)}, " \
        "#{lap_frames.to_i})"
      )
      true
    end

    def consume_downloaded_ghost
      res = @downloaded_ghost
      @downloaded_ghost = nil
      res
    end

    def poll
      @upload_notice_timer -= 1 if @upload_notice_timer > 0
      return unless enabled?

      poll_leaderboard if @lb_state == :loading
      poll_ghost       if @gh_state == :loading
      poll_upload      if @up_state == :loading
    end

    private

    def poll_leaderboard
      st = Browser.eval_str("window.__rdNet.lbState")
      if st == "done"
        meta = Browser.eval_str("window.__rdNet.lbMeta")
        tot, mr, ml = OnlineClient.parse_leaderboard_meta(meta)
        cnt = Browser.eval_num("window.__rdNet.lbCount()").to_i
        rows = []
        i = 0
        while i < cnt
          line = Browser.eval_str("window.__rdNet.lbRow(#{i})")
          entry = OnlineClient.parse_leaderboard_row(line)
          rows << entry if entry
          i += 1
        end
        @lb_total         = tot
        @lb_my_rank       = mr
        @lb_my_lap_frames = ml
        @lb_entries       = rows
        @lb_error         = ""
        @lb_state         = :done
      elsif st == "error"
        @lb_error = Browser.eval_str("window.__rdNet.lbErr")
        @lb_state = :error
      end
    end

    def poll_ghost
      st = Browser.eval_str("window.__rdNet.ghState")
      if st == "done"
        total_len = Browser.eval_num("window.__rdNet.ghLen()").to_i
        if total_len <= 0
          @gh_error = "empty ghost data"
          @gh_state = :error
          return
        end
        buf = +""
        off = 0
        while off < total_len
          part = Browser.eval_str("window.__rdNet.ghSlice(#{off}, #{ONLINE_CHUNK_SIZE})")
          break if part.empty?
          buf << part
          off += part.length
        end
        @downloaded_ghost = [@gh_pending_entry, @gh_pending_key, buf]
        @gh_pending_entry = nil
        @gh_pending_key   = ""
        @gh_error         = ""
        @gh_state         = :idle
      elsif st == "error"
        @gh_error         = Browser.eval_str("window.__rdNet.ghErr")
        @gh_pending_entry = nil
        @gh_pending_key   = ""
        @gh_state         = :error
      end
    end

    def poll_upload
      st = Browser.eval_str("window.__rdNet.upState")
      if st == "done"
        res = Browser.eval_str("window.__rdNet.upRes")
        parts = res.split("\t")
        if parts.length >= 4 && parts[0] == "OK"
          updated = (parts[1].to_i == 1)
          rank = parts[3].to_i
          if updated
            show_notice("ONLINE RANK ##{rank}!", color: [255, 224, 72], frames: 210)
          else
            show_notice("ONLINE BEST ##{rank}", color: [105, 240, 148], frames: 180)
          end
          # 次回ランキング表示時に最新化されるようにリセット
          @lb_state = :idle
        else
          show_notice("ONLINE SAVED", color: [105, 240, 148], frames: 150)
          @lb_state = :idle
        end
        @up_state = :done
      elsif st == "error"
        err = Browser.eval_str("window.__rdNet.upErr")
        short_err = err.to_s.gsub(/[\r\n\t]+/, " ").strip
        short_err = short_err[0, 28] if short_err.length > 28
        msg = short_err.empty? ? "UPLOAD FAILED" : "UPLOAD ERR: #{short_err}"
        show_notice(msg, color: [255, 112, 102], frames: 240)
        @up_state = :error
      end
    end

    def load_identity
      stored_cid = Browser.storage_get(ONLINE_STORAGE_CLIENT)
      if stored_cid.nil? || stored_cid.length < 8
        stored_cid = Browser.eval_str("window.__rdNet.genClientId()")
        if stored_cid.length >= 8
          Browser.storage_set(ONLINE_STORAGE_CLIENT, stored_cid)
        end
      end
      @client_id = stored_cid || ""

      stored_name = Browser.storage_get(ONLINE_STORAGE_NAME)
      @player_name = stored_name ? OnlineClient.sanitize_name(stored_name) : ""
    end

    def init_js_bridge
      default_url = OnlineClient.js_quote(@api_base)
      code = <<~JS
        (function() {
          if (window.__rdNet) return;
          var qApi = "";
          try {
            var sp = new URLSearchParams(window.location.search);
            qApi = (sp.get("api") || "").trim();
          } catch (_e) {}
          var base = qApi || #{default_url};
          while (base.length > 0 && base.charAt(base.length - 1) === "/") {
            base = base.slice(0, -1);
          }
          window.__rdNet = {
            apiBase: base,
            lbReq: 0, lbState: "idle", lbMeta: "", lbRows: [], lbErr: "",
            ghReq: 0, ghState: "idle", ghData: "", ghErr: "",
            upState: "idle", upBuf: "", upRes: "", upErr: "",
            genClientId: function() {
              var chars = "abcdefghijklmnopqrstuvwxyz0123456789";
              var out = "rd_";
              if (window.crypto && window.crypto.getRandomValues) {
                var arr = new Uint8Array(16);
                window.crypto.getRandomValues(arr);
                for (var i = 0; i < arr.length; i++) {
                  out += chars.charAt(arr[i] % chars.length);
                }
              } else {
                for (var j = 0; j < 16; j++) {
                  out += chars.charAt(Math.floor(Math.random() * chars.length));
                }
              }
              return out;
            },
            fetchLb: function(courseKey, clientId) {
              var self = this;
              var reqId = ++self.lbReq;
              self.lbState = "loading";
              self.lbMeta = "";
              self.lbRows = [];
              self.lbErr = "";
              var url = self.apiBase + "/api/leaderboard?format=tsv&limit=10"
                + "&course_key=" + encodeURIComponent(courseKey)
                + "&client_id=" + encodeURIComponent(clientId || "");
              fetch(url, { method: "GET" })
                .then(function(r) {
                  if (!r.ok) throw new Error("HTTP " + r.status);
                  return r.text();
                })
                .then(function(txt) {
                  if (reqId !== self.lbReq) return;
                  var lines = txt.split("\\n");
                  self.lbMeta = lines.length > 0 ? lines[0] : "";
                  self.lbRows = lines.length > 1 ? lines.slice(1).filter(function(s) { return s.length > 0; }) : [];
                  self.lbState = "done";
                })
                .catch(function(e) {
                  if (reqId !== self.lbReq) return;
                  self.lbErr = (e && e.message) ? String(e.message) : "network error";
                  self.lbState = "error";
                });
            },
            lbCount: function() { return this.lbRows.length; },
            lbRow: function(i) { return (i >= 0 && i < this.lbRows.length) ? this.lbRows[i] : ""; },
            fetchGh: function(recordId) {
              var self = this;
              var reqId = ++self.ghReq;
              self.ghState = "loading";
              self.ghData = "";
              self.ghErr = "";
              var url = self.apiBase + "/api/ghosts/" + encodeURIComponent(String(recordId));
              fetch(url, { method: "GET" })
                .then(function(r) {
                  if (!r.ok) throw new Error("HTTP " + r.status);
                  return r.text();
                })
                .then(function(txt) {
                  if (reqId !== self.ghReq) return;
                  self.ghData = txt;
                  self.ghState = "done";
                })
                .catch(function(e) {
                  if (reqId !== self.ghReq) return;
                  self.ghErr = (e && e.message) ? String(e.message) : "network error";
                  self.ghState = "error";
                });
            },
            ghLen: function() { return this.ghData.length; },
            ghSlice: function(off, len) { return this.ghData.slice(off, off + len); },
            upClear: function() {
              this.upBuf = "";
              this.upRes = "";
              this.upErr = "";
            },
            upAppend: function(chunk) {
              this.upBuf += chunk;
            },
            upSend: function(courseKey, clientId, playerName, lapFrames) {
              var self = this;
              self.upState = "loading";
              self.upRes = "";
              self.upErr = "";
              var payload = JSON.stringify({
                course_key: courseKey,
                client_id: clientId,
                player_name: playerName,
                lap_frames: lapFrames,
                ghost_data: self.upBuf
              });
              self.upBuf = "";
              fetch(self.apiBase + "/api/records?format=tsv", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: payload
              })
                .then(function(r) {
                  return r.text().then(function(t) {
                    if (!r.ok) throw new Error(t || ("HTTP " + r.status));
                    return t;
                  });
                })
                .then(function(txt) {
                  self.upRes = txt;
                  self.upState = "done";
                })
                .catch(function(e) {
                  self.upErr = (e && e.message) ? String(e.message) : "network error";
                  self.upState = "error";
                });
            }
          };
        })();
      JS
      Browser.eval(code)
    end
  end
end
