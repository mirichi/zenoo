// Rally Drift Online Ranking & Ghost API (Cloudflare Workers + D1)
//
// 依存パッケージなし（Cloudflare 管理画面の Edit code にそのまま貼り付け可能）。
// バインディング:
//   - D1 データベース: 変数名 DB
//   - 環境変数（任意）: ALLOWED_ORIGINS（カンマ区切り、未設定時は "*"）

const COURSES = {
  practice: 360,        // 6s
  mixed_rally: 540,     // 9s
  high_speed: 600,      // 10s
  touge_stage_v2: 1200, // 20s
  rally_ss_v2: 1500     // 25s
};

const CAR_IDS = ["mild", "rally", "wild"];
const ALLOWED_COURSE_KEYS = {};
for (const cid of Object.keys(COURSES)) {
  for (const carId of CAR_IDS) {
    ALLOWED_COURSE_KEYS[`${cid}_${carId}`] = COURSES[cid];
  }
}

const MAX_LAP_FRAMES = 18000;
const MAX_GHOST_BYTES = 120000;
const MAX_PLAYER_NAME_LEN = 12;
const RATE_LIMIT_MS = 3000;
const MAX_FRAME_STEP_DIST = 45.0;
const CLIENT_ID_RE = /^[a-zA-Z0-9_-]{8,64}$/;
const INT_RE = /^-?\d+$/;

function buildCorsHeaders(request, env) {
  const origin = request.headers.get("Origin") || "";
  const rawAllowed = (env && env.ALLOWED_ORIGINS ? String(env.ALLOWED_ORIGINS) : "").trim();
  let allowOrigin = "*";

  if (rawAllowed && rawAllowed !== "*") {
    const allowedList = rawAllowed
      .split(",")
      .map((s) => s.trim())
      .filter((s) => s.length > 0);
    if (allowedList.includes(origin)) {
      allowOrigin = origin;
    } else if (allowedList.length > 0) {
      allowOrigin = allowedList[0];
    }
  }

  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type",
    "Access-Control-Max-Age": "86400",
    "Vary": "Origin"
  };
}

function jsonResponse(data, status, corsHeaders, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...corsHeaders,
      ...extraHeaders
    }
  });
}

function textResponse(body, status, corsHeaders, extraHeaders = {}) {
  return new Response(body, {
    status,
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      ...corsHeaders,
      ...extraHeaders
    }
  });
}

function sanitizePlayerName(raw) {
  if (typeof raw !== "string") return "DRIVER";
  // 制御文字・タブ・改行を除去し、連続空白を整理
  const cleaned = raw
    .replace(/[\u0000-\u001F\u007F\t\r\n]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  if (!cleaned) return "DRIVER";
  return Array.from(cleaned).slice(0, MAX_PLAYER_NAME_LEN).join("");
}

function parseStrictInt(str) {
  if (typeof str !== "string" || !INT_RE.test(str)) return null;
  const n = Number(str);
  return Number.isSafeInteger(n) ? n : null;
}

function validateGhostData(courseKey, lapFrames, ghostData) {
  if (typeof ghostData !== "string" || ghostData.length === 0) {
    return { ok: false, error: "ghost_data is required" };
  }

  const byteLen = new TextEncoder().encode(ghostData).length;
  if (byteLen > MAX_GHOST_BYTES) {
    return { ok: false, error: "ghost_data exceeds size limit" };
  }

  const minFrames = ALLOWED_COURSE_KEYS[courseKey];
  const lines = ghostData.split("\n");
  if (lines.length !== 2) {
    return { ok: false, error: "ghost_data must have exactly 2 lines" };
  }

  const hdr = lines[0].split("|");
  if (hdr.length < 8) {
    return { ok: false, error: "invalid ghost header" };
  }
  if (hdr[0] !== "RDG1") {
    return { ok: false, error: "unsupported ghost format" };
  }
  if (hdr[1] !== courseKey) {
    return { ok: false, error: "ghost course_key mismatch" };
  }

  const hdrLapFrames = parseStrictInt(hdr[2]);
  const len = parseStrictInt(hdr[3]);
  const stride = parseStrictInt(hdr[4]);
  const s0 = parseStrictInt(hdr[5]);
  const s1 = parseStrictInt(hdr[6]);
  const s2 = parseStrictInt(hdr[7]);

  if (
    hdrLapFrames === null ||
    len === null ||
    stride === null ||
    s0 === null ||
    s1 === null ||
    s2 === null
  ) {
    return { ok: false, error: "non-integer ghost header value" };
  }
  if (hdrLapFrames !== lapFrames) {
    return { ok: false, error: "ghost lap_frames mismatch" };
  }
  if (stride < 1 || stride > 8) {
    return { ok: false, error: "invalid ghost stride" };
  }
  if (len < 2 || len > MAX_LAP_FRAMES) {
    return { ok: false, error: "invalid ghost frame count" };
  }
  if (len < minFrames || Math.abs(len - lapFrames) > 120) {
    return { ok: false, error: "ghost duration mismatch" };
  }

  const tokens = lines[1].split(";");
  if (tokens.length < 10) {
    return { ok: false, error: "too few ghost samples" };
  }

  let minProg = 1.0;
  let maxProg = 0.0;
  let prevX = 0.0;
  let prevY = 0.0;
  let prevIdx = 0;

  for (let i = 0; i < tokens.length; i++) {
    const fields = tokens[i].split(",");
    if (fields.length < 6) {
      return { ok: false, error: "invalid ghost sample format" };
    }

    const ix = parseStrictInt(fields[0]);
    const iy = parseStrictInt(fields[1]);
    const ih = parseStrictInt(fields[2]);
    const iw = parseStrictInt(fields[3]);
    const ip = parseStrictInt(fields[4]);
    const ia = parseStrictInt(fields[5]);
    if (ix === null || iy === null || ih === null || iw === null || ip === null || ia === null) {
      return { ok: false, error: "non-integer ghost sample value" };
    }
    if (ia < 0 || ia > 4) {
      return { ok: false, error: "invalid ghost action code" };
    }

    const cx = ix * 0.1;
    const cy = iy * 0.1;
    const cp = ip * 0.0001;
    if (cp < -0.05 || cp > 1.05) {
      return { ok: false, error: "invalid ghost progress value" };
    }
    if (cp < minProg) minProg = cp;
    if (cp > maxProg) maxProg = cp;

    let curIdx = i * stride;
    if (curIdx >= len || i === tokens.length - 1) {
      curIdx = len - 1;
    }

    if (i > 0) {
      const span = Math.max(1, curIdx - prevIdx);
      const dist = Math.hypot(cx - prevX, cy - prevY);
      const distPerFrame = dist / span;
      if (distPerFrame > MAX_FRAME_STEP_DIST) {
        return { ok: false, error: "ghost movement speed anomaly detected" };
      }
    }

    prevX = cx;
    prevY = cy;
    prevIdx = curIdx;
  }

  if (minProg > 0.30 || maxProg < 0.70) {
    return { ok: false, error: "ghost progress range is incomplete" };
  }

  return { ok: true, sectors: `${s0},${s1},${s2}` };
}

async function computeRank(db, courseKey, lapFrames, updatedAt) {
  const row = await db
    .prepare(
      `SELECT COUNT(*) + 1 AS rank
       FROM records
       WHERE course_key = ?
         AND (lap_frames < ? OR (lap_frames = ? AND updated_at < ?))`
    )
    .bind(courseKey, lapFrames, lapFrames, updatedAt)
    .first();
  return row ? Number(row.rank) : 1;
}

async function handleLeaderboard(url, env, corsHeaders) {
  const courseKey = (url.searchParams.get("course_key") || "").trim();
  if (!ALLOWED_COURSE_KEYS[courseKey]) {
    return jsonResponse({ ok: false, error: "invalid course_key" }, 400, corsHeaders);
  }

  let limit = parseInt(url.searchParams.get("limit") || "10", 10);
  if (!Number.isFinite(limit) || limit < 1) limit = 10;
  if (limit > 50) limit = 50;

  const clientId = (url.searchParams.get("client_id") || "").trim();
  const format = (url.searchParams.get("format") || "json").toLowerCase();

  const totalRow = await env.DB
    .prepare("SELECT COUNT(*) AS cnt FROM records WHERE course_key = ?")
    .bind(courseKey)
    .first();
  const total = totalRow ? Number(totalRow.cnt) : 0;

  const res = await env.DB
    .prepare(
      `SELECT id, client_id, player_name, lap_frames, sectors, updated_at
       FROM records
       WHERE course_key = ?
       ORDER BY lap_frames ASC, updated_at ASC
       LIMIT ?`
    )
    .bind(courseKey, limit)
    .all();

  const rows = res.results || [];
  let myRank = 0;
  let myLapFrames = 0;
  if (clientId && CLIENT_ID_RE.test(clientId)) {
    const mine = await env.DB
      .prepare(
        "SELECT lap_frames, updated_at FROM records WHERE course_key = ? AND client_id = ?"
      )
      .bind(courseKey, clientId)
      .first();
    if (mine) {
      myLapFrames = Number(mine.lap_frames);
      myRank = await computeRank(env.DB, courseKey, myLapFrames, Number(mine.updated_at));
    }
  }

  if (format === "tsv") {
    const lines = [`META\t${total}\t${myRank}\t${myLapFrames}`];
    for (const r of rows) {
      const safeName = sanitizePlayerName(String(r.player_name || ""));
      const isMe = clientId && r.client_id === clientId ? 1 : 0;
      lines.push(`${r.id}\t${safeName}\t${r.lap_frames}\t${isMe}`);
    }
    return textResponse(lines.join("\n"), 200, corsHeaders, {
      "Cache-Control": "no-store"
    });
  }

  const entries = rows.map((r, idx) => ({
    rank: idx + 1,
    id: Number(r.id),
    player_name: sanitizePlayerName(String(r.player_name || "")),
    lap_frames: Number(r.lap_frames),
    sectors: String(r.sectors || ""),
    updated_at: Number(r.updated_at),
    is_me: Boolean(clientId && r.client_id === clientId)
  }));

  return jsonResponse(
    {
      ok: true,
      course_key: courseKey,
      total,
      my_rank: myRank,
      my_lap_frames: myLapFrames,
      entries
    },
    200,
    corsHeaders,
    { "Cache-Control": "no-store" }
  );
}

async function handleGetGhost(recordIdStr, env, corsHeaders) {
  if (!/^\d+$/.test(recordIdStr)) {
    return textResponse("invalid record id", 400, corsHeaders);
  }
  const recordId = Number(recordIdStr);
  const row = await env.DB
    .prepare("SELECT ghost_data FROM ghosts WHERE record_id = ?")
    .bind(recordId)
    .first();

  if (!row || !row.ghost_data) {
    return textResponse("ghost not found", 404, corsHeaders);
  }
  return textResponse(String(row.ghost_data), 200, corsHeaders, {
    "Cache-Control": "public, max-age=60"
  });
}

async function handlePostRecord(request, url, env, corsHeaders) {
  const format = (url.searchParams.get("format") || "json").toLowerCase();
  const fail = (status, msg) => {
    if (format === "tsv") {
      return textResponse(`ERR\t${msg}`, status, corsHeaders);
    }
    return jsonResponse({ ok: false, error: msg }, status, corsHeaders);
  };

  let body;
  try {
    body = await request.json();
  } catch (_e) {
    return fail(400, "invalid JSON body");
  }

  const courseKey = typeof body.course_key === "string" ? body.course_key.trim() : "";
  const minFrames = ALLOWED_COURSE_KEYS[courseKey];
  if (!minFrames) {
    return fail(400, "invalid course_key");
  }

  const clientId = typeof body.client_id === "string" ? body.client_id.trim() : "";
  if (!CLIENT_ID_RE.test(clientId)) {
    return fail(400, "invalid client_id");
  }

  const lapFrames = Number(body.lap_frames);
  if (!Number.isInteger(lapFrames) || lapFrames < minFrames || lapFrames > MAX_LAP_FRAMES) {
    return fail(400, "lap_frames out of allowed range");
  }

  const playerName = sanitizePlayerName(body.player_name);
  const validation = validateGhostData(courseKey, lapFrames, body.ghost_data);
  if (!validation.ok) {
    return fail(400, validation.error);
  }

  const now = Date.now();
  const existing = await env.DB
    .prepare(
      "SELECT id, lap_frames, updated_at FROM records WHERE course_key = ? AND client_id = ?"
    )
    .bind(courseKey, clientId)
    .first();

  if (existing && now - Number(existing.updated_at) < RATE_LIMIT_MS) {
    return fail(429, "too many requests");
  }

  let updated = false;
  let recordId = 0;
  let finalFrames = lapFrames;
  let finalUpdatedAt = now;

  if (!existing) {
    const ins = await env.DB
      .prepare(
        `INSERT INTO records (course_key, client_id, player_name, lap_frames, sectors, updated_at)
         VALUES (?, ?, ?, ?, ?, ?)`
      )
      .bind(courseKey, clientId, playerName, lapFrames, validation.sectors, now)
      .run();
    recordId = Number(ins.meta.last_row_id);
    await env.DB
      .prepare("INSERT OR REPLACE INTO ghosts (record_id, ghost_data) VALUES (?, ?)")
      .bind(recordId, body.ghost_data)
      .run();
    updated = true;
  } else if (lapFrames < Number(existing.lap_frames)) {
    recordId = Number(existing.id);
    await env.DB
      .prepare(
        `UPDATE records
         SET player_name = ?, lap_frames = ?, sectors = ?, updated_at = ?
         WHERE id = ?`
      )
      .bind(playerName, lapFrames, validation.sectors, now, recordId)
      .run();
    await env.DB
      .prepare("INSERT OR REPLACE INTO ghosts (record_id, ghost_data) VALUES (?, ?)")
      .bind(recordId, body.ghost_data)
      .run();
    updated = true;
  } else {
    recordId = Number(existing.id);
    finalFrames = Number(existing.lap_frames);
    finalUpdatedAt = Number(existing.updated_at);
    updated = false;
  }

  const rank = await computeRank(env.DB, courseKey, finalFrames, finalUpdatedAt);

  if (format === "tsv") {
    return textResponse(`OK\t${updated ? 1 : 0}\t${recordId}\t${rank}`, 200, corsHeaders);
  }
  return jsonResponse({ ok: true, updated, id: recordId, rank }, 200, corsHeaders);
}

export default {
  async fetch(request, env) {
    const corsHeaders = buildCorsHeaders(request, env);
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders });
    }

    const url = new URL(request.url);
    const path = url.pathname;

    try {
      if (request.method === "GET" && path === "/api/health") {
        return jsonResponse({ ok: true, service: "rally-drift-ghost-api" }, 200, corsHeaders);
      }

      if (request.method === "GET" && path === "/api/leaderboard") {
        return await handleLeaderboard(url, env, corsHeaders);
      }

      if (request.method === "GET" && path.startsWith("/api/ghosts/")) {
        const recordIdStr = path.slice("/api/ghosts/".length);
        return await handleGetGhost(recordIdStr, env, corsHeaders);
      }

      if (request.method === "POST" && path === "/api/records") {
        return await handlePostRecord(request, url, env, corsHeaders);
      }

      return jsonResponse({ ok: false, error: "not found" }, 404, corsHeaders);
    } catch (err) {
      const message = err && err.message ? err.message : "internal error";
      return jsonResponse({ ok: false, error: message }, 500, corsHeaders);
    }
  }
};
