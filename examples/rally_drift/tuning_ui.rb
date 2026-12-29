# frozen_string_literal: true

require "zenoo/ext/ui"

module RallyDrift
  class TuningUI
    def initialize(config, courses)
      @config           = config
      @courses          = courses
      @on_reset_car     = nil
      @on_course_change = nil
      @panel_visible    = true
      @stage            = UI::Stage.new(theme: :compact)

      # 右上に常時表示のコース切替ドロップダウン（パネル収納時も操作可能）
      course_names = []
      i = 0
      while i < courses.length
        course_names << courses[i].name
        i += 1
      end
      @course_dropdown = @stage.dropdown(course_names, @config.course_index, width: 204.0, height: 24.0)
      @course_dropdown.x = SCREEN_W - 344.0
      @course_dropdown.y = 8.0
      @course_dropdown.on_change do |idx, _item|
        @on_course_change.call(idx) if @on_course_change
      end

      # 右上に常時表示の折りたたみボタン
      @toggle_btn = @stage.button("Hide Tuning [T]", width: 120.0, height: 24.0)
      @toggle_btn.x = SCREEN_W - 132.0
      @toggle_btn.y = 8.0
      @toggle_btn.on_click do
        set_panel_visible(!@panel_visible)
      end

      # チューニングパネル本体（ScrollView は使わず 1 画面に収めるコンパクト配置）
      @win = @stage.window(
        "Drift Tuning [T]",
        SCREEN_W - 292.0, 36.0,
        width: 280.0, height: 672.0,
        resizable: false, padding: 6.0, gap: 3.0
      )

      # プリセット行
      preset_row = @win.hbox(padding: 0.0, gap: 6.0, height: 24.0)
      @btn_rally = preset_row.button("Rally", flex: 1.0, height: 22.0)
      @btn_wild  = preset_row.button("Wild",  flex: 1.0, height: 22.0)
      @btn_mild  = preset_row.button("Mild",  flex: 1.0, height: 22.0)

      @btn_rally.on_click { apply_preset(:rally) }
      @btn_wild.on_click  { apply_preset(:wild) }
      @btn_mild.on_click  { apply_preset(:mild) }

      @win.divider

      # スライダー 8種（コールバック二重捕捉を避けるため個別に .on_change 登録）
      @sl_oversteer = @win.stacked_slider("Oversteer Torque", @config.oversteer_gain, 4.0, 30.0, step: 0.5, format: "%.1f")
      @sl_oversteer.on_change { |v| @config.oversteer_gain = v }

      @sl_counter = @win.stacked_slider("Counter Authority", @config.counter_gain, 0.8, 2.0, step: 0.05, format: "%.2f", unit: "x")
      @sl_counter.on_change { |v| @config.counter_gain = v }

      @sl_trigger = @win.stacked_slider("Drift Trigger Deg", @config.drift_trigger_deg, 10.0, 50.0, step: 1.0, format: "%.0f", unit: "deg")
      @sl_trigger.on_change { |v| @config.drift_trigger_deg = v }

      @sl_damping = @win.stacked_slider("Drift Yaw Damping", @config.yaw_damping_drift, 3.0, 11.0, step: 0.1, format: "%.1f")
      @sl_damping.on_change { |v| @config.yaw_damping_drift = v }

      @sl_steer = @win.stacked_slider("Steer Power", @config.steer_power, 12.0, 36.0, step: 0.5, format: "%.1f")
      @sl_steer.on_change { |v| @config.steer_power = v }

      @sl_tarmac = @win.stacked_slider("Tarmac Drift Grip", @config.tarmac_drift_lat, 1.0, 6.0, step: 0.1, format: "%.1f")
      @sl_tarmac.on_change { |v| @config.tarmac_drift_lat = v }

      @sl_gravel = @win.stacked_slider("Gravel Drift Grip", @config.gravel_drift_lat, 0.8, 4.5, step: 0.05, format: "%.2f")
      @sl_gravel.on_change { |v| @config.gravel_drift_lat = v }

      @sl_speed = @win.stacked_slider("Top Speed", @config.max_speed, 450.0, 1100.0, step: 10.0, format: "%.0f")
      @sl_speed.on_change { |v| @config.max_speed = v }

      @win.divider

      # トグル群（2列コンパクト配置）
      row_t1 = @win.hbox(padding: 0.0, gap: 4.0, height: 21.0)
      @cb_vectors = row_t1.checkbox("Vectors [V]", @config.show_vectors, flex: 1.0)
      @cb_vectors.on_change { |val| @config.show_vectors = val }
      @cb_ghost = row_t1.checkbox("Ghost [G]", @config.show_ghost, flex: 1.0)
      @cb_ghost.on_change { |val| @config.show_ghost = val }

      row_t2 = @win.hbox(padding: 0.0, gap: 4.0, height: 21.0)
      @cb_ghost_line = row_t2.checkbox("Best Line [B]", @config.show_ghost_line, flex: 1.0)
      @cb_ghost_line.on_change { |val| @config.show_ghost_line = val }
      @cb_pace_notes = row_t2.checkbox("Pace Notes [P]", @config.show_pace_notes, flex: 1.0)
      @cb_pace_notes.on_change { |val| @config.show_pace_notes = val }

      row_t3 = @win.hbox(padding: 0.0, gap: 4.0, height: 21.0)
      @cb_cpus = row_t3.checkbox("CPU Rivals", @config.show_cpus, flex: 1.0)
      @cb_cpus.on_change { |val| @config.show_cpus = val }
      @cb_sound = row_t3.checkbox("Sound [M]", @config.sound_enabled, flex: 1.0)
      @cb_sound.on_change { |val| @config.sound_enabled = val }

      row_t4 = @win.hbox(padding: 0.0, gap: 4.0, height: 21.0)
      @cb_rumble = row_t4.checkbox("Gamepad Rumble", @config.rumble_enabled, flex: 1.0)
      @cb_rumble.on_change { |val| @config.rumble_enabled = val }

      # アクションボタン
      act_row = @win.hbox(padding: 0.0, gap: 6.0, height: 26.0)
      btn_reset = act_row.button("Reset Car [R]", flex: 1.0, height: 24.0)
      btn_reset.on_click { @on_reset_car.call if @on_reset_car }

      btn_def = act_row.button("Defaults", flex: 1.0, height: 24.0)
      btn_def.on_click { apply_preset(:rally) }

      update_preset_highlight
    end

    def on_reset_car(&block)
      @on_reset_car = block
    end

    def on_course_change(&block)
      @on_course_change = block
    end

    def panel_visible?; @panel_visible; end

    def set_panel_visible(vis)
      @panel_visible = vis ? true : false
      @win.visible = @panel_visible
      @toggle_btn.label = @panel_visible ? "Hide Tuning [T]" : "Show Tuning [T]"
    end

    def toggle_panel
      set_panel_visible(!@panel_visible)
    end

    def apply_preset(name)
      @config.apply_preset(name)
      sync_from_config
    end

    def sync_from_config
      @sl_oversteer.value = @config.oversteer_gain
      @sl_counter.value   = @config.counter_gain
      @sl_trigger.value   = @config.drift_trigger_deg
      @sl_damping.value   = @config.yaw_damping_drift
      @sl_steer.value     = @config.steer_power
      @sl_tarmac.value    = @config.tarmac_drift_lat
      @sl_gravel.value    = @config.gravel_drift_lat
      @sl_speed.value     = @config.max_speed

      @cb_vectors.checked    = @config.show_vectors
      @cb_ghost.checked      = @config.show_ghost
      @cb_ghost_line.checked = @config.show_ghost_line
      @cb_pace_notes.checked = @config.show_pace_notes
      @cb_cpus.checked       = @config.show_cpus
      @cb_sound.checked      = @config.sound_enabled
      @cb_rumble.checked     = @config.rumble_enabled

      @course_dropdown.selected_index = @config.course_index
      update_preset_highlight
    end

    def update
      @stage.update
    end

    def draw
      @stage.draw
    end

    private

    def update_preset_highlight
      p = @config.preset_name
      @btn_rally.active = (p == :rally)
      @btn_wild.active  = (p == :wild)
      @btn_mild.active  = (p == :mild)
    end
  end
end
