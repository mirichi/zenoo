# frozen_string_literal: true

module StratoVanguard
  SCREEN_W = 1280
  SCREEN_H = 720
  BLOOM_W  = 320
  BLOOM_H  = 180
  DT       = 1.0 / 60.0
  DEG2RAD  = Math::PI / 180.0
  TWO_PI   = Math::PI * 2.0

  # 飛行エリア境界 (右手系: X=右, Y=上, Z=-奥)
  PLAY_X_MAX = 15.5
  PLAY_Y_MIN = 1.4
  PLAY_Y_MAX = 11.5
  PLAYER_Z   = 0.0

  # 速度定数 (m/s 相当)
  BASE_SPEED  = 118.0
  BOOST_SPEED = 205.0
  BRAKE_SPEED = 72.0

  # セクター距離設定 (約 65 秒前後でボス到達するテンポ)
  SECTOR_LENGTH = 2600.0
  BOSS_DISTANCE = 7800.0

  # 3 つの時間帯・エリアパレット
  # ※ GLSL uniform 用の 0.0..1.0 カラー定数 (公開 Ruby API では 0..255 を使用)
  SECTORS = [
    {
      name: "SECTOR 01 — EMERALD PLAINS",
      short_name: "EMERALD PLAINS",
      sky_top:      [0.09, 0.30, 0.72, 1.0],
      sky_mid:      [0.24, 0.56, 0.88, 1.0],
      sky_horizon:  [0.72, 0.90, 0.98, 1.0],
      sun_color:    [1.00, 0.96, 0.82, 1.0],
      sun_pos:      [0.54, 0.24],
      cloud_color:  [0.98, 0.99, 1.00, 1.0],
      mtn_far:      [0.34, 0.52, 0.68, 1.0],
      mtn_near:     [0.20, 0.42, 0.38, 1.0],
      ground_a:     [0.14, 0.54, 0.22, 1.0],
      ground_b:     [0.20, 0.64, 0.28, 1.0],
      river_color:  [0.12, 0.56, 0.92, 1.0],
      lane_color:   [0.92, 0.96, 0.88, 1.0],
      side_color:   [0.44, 0.40, 0.32, 1.0],
      fog_color:    [0.64, 0.84, 0.95, 1.0],
      light_dir:    [-0.38, -0.78, -0.49],
      light_color:  [1.00, 0.98, 0.92],
      ambient:      [0.30, 0.38, 0.48],
      rim_color:    [0.55, 0.82, 1.00],
      mode:         0.0
    },
    {
      name: "SECTOR 02 — CRIMSON CANYON",
      short_name: "CRIMSON CANYON",
      sky_top:      [0.22, 0.14, 0.38, 1.0],
      sky_mid:      [0.72, 0.32, 0.24, 1.0],
      sky_horizon:  [1.00, 0.72, 0.36, 1.0],
      sun_color:    [1.00, 0.88, 0.52, 1.0],
      sun_pos:      [0.48, 0.30],
      cloud_color:  [1.00, 0.78, 0.62, 1.0],
      mtn_far:      [0.48, 0.24, 0.32, 1.0],
      mtn_near:     [0.42, 0.18, 0.16, 1.0],
      ground_a:     [0.56, 0.24, 0.14, 1.0],
      ground_b:     [0.68, 0.33, 0.18, 1.0],
      river_color:  [0.88, 0.42, 0.18, 1.0],
      lane_color:   [1.00, 0.86, 0.58, 1.0],
      side_color:   [0.38, 0.16, 0.12, 1.0],
      fog_color:    [0.92, 0.58, 0.38, 1.0],
      light_dir:    [-0.18, -0.42, -0.89],
      light_color:  [1.00, 0.78, 0.52],
      ambient:      [0.32, 0.22, 0.28],
      rim_color:    [1.00, 0.68, 0.36],
      mode:         1.0
    },
    {
      name: "SECTOR 03 — TWILIGHT CITADEL",
      short_name: "TWILIGHT CITADEL",
      sky_top:      [0.04, 0.05, 0.16, 1.0],
      sky_mid:      [0.14, 0.12, 0.34, 1.0],
      sky_horizon:  [0.38, 0.24, 0.52, 1.0],
      sun_color:    [0.85, 0.64, 1.00, 1.0],
      sun_pos:      [0.50, 0.26],
      cloud_color:  [0.46, 0.36, 0.68, 1.0],
      mtn_far:      [0.18, 0.14, 0.32, 1.0],
      mtn_near:     [0.10, 0.12, 0.24, 1.0],
      ground_a:     [0.09, 0.13, 0.22, 1.0],
      ground_b:     [0.13, 0.19, 0.30, 1.0],
      river_color:  [0.06, 0.52, 0.78, 1.0],
      lane_color:   [0.24, 0.92, 1.00, 1.0],
      side_color:   [0.24, 0.18, 0.32, 1.0],
      fog_color:    [0.26, 0.20, 0.42, 1.0],
      light_dir:    [0.25, -0.68, -0.69],
      light_color:  [0.78, 0.84, 1.00],
      ambient:      [0.20, 0.22, 0.34],
      rim_color:    [0.28, 0.90, 1.00],
      mode:         2.0
    }
  ]

  # コックピット通信メッセージテーブル
  COMMS = {
    launch:     { sender: "COMMANDER", color: [96, 224, 255, 255],  text: "ALL UNITS SCRAMBLE! BREAK THROUGH AT MACH SPEED!" },
    boost:      { sender: "WINGMAN",   color: [120, 255, 168, 255], text: "AFTERBURNER ONLINE! KEEP IT LOW AND FAST!" },
    nearmiss:   { sender: "PILOT",     color: [255, 220, 96, 255],  text: "WHOA! CLOSE SHAVE — SPEED BONUS!" },
    sector2:    { sender: "COMMANDER", color: [255, 178, 92, 255],  text: "ENTERING CRIMSON CANYON. WATCH FOR TURRETS!" },
    sector3:    { sender: "WINGMAN",   color: [196, 152, 255, 255], text: "CITADEL GRID AHEAD! FORTRESS SIGNAL DETECTED!" },
    boss:       { sender: "COMMANDER", color: [255, 92, 110, 255],  text: "WARNING! SKY FORTRESS VALKYRIE! DESTROY THE WINGS!" },
    wings_down: { sender: "WINGMAN",   color: [255, 232, 110, 255], text: "SHIELD DOWN! STRIKE THE CENTRAL CORE NOW!" },
    victory:    { sender: "COMMANDER", color: [110, 255, 180, 255], text: "TARGET DESTROYED! OUTSTANDING FLYING, VANGUARD!" }
  }

  def self.lerp_f(a, b, t)
    a + (b - a) * t
  end

  def self.clamp_f(v, lo, hi)
    return lo if v < lo
    return hi if v > hi
    v
  end

  def self.lerp_arr(a, b, t, out)
    n = a.length
    i = 0
    while i < n
      out[i] = a[i] + (b[i] - a[i]) * t
      i += 1
    end
    out
  end
end
