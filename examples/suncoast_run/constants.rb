# frozen_string_literal: true

module SuncoastRun
  SCREEN_W = 1280
  SCREEN_H = 720
  BLOOM_W  = 320
  BLOOM_H  = 180

  DT       = 1.0 / 60.0
  TWO_PI   = Math::PI * 2.0
  DEG_RAD  = Math::PI / 180.0

  # 擬似3D投影定数
  SEG_LEN       = 200.0
  ROAD_HALF_W   = 1150.0
  CAMERA_HEIGHT = 1040.0
  CAMERA_DEPTH  = 0.84
  DRAW_DISTANCE = 190
  HORIZON_BASE  = 324.0

  # 走行物理・スピード定数 (ワールド座標/秒、表示最高速 293 km/h)
  MAX_SPEED_LO    = 11600.0
  MAX_SPEED_HI    = 16600.0
  MAX_SPEED_SLIP  = MAX_SPEED_HI * 1.075
  MAX_SPEED_BOOST = MAX_SPEED_HI * 1.045
  KMH_PER_WORLD   = 293.0 / MAX_SPEED_HI
  ACCEL_LO        = 5600.0
  ACCEL_HI        = 4100.0
  BRAKE_DECEL     = 14000.0
  COAST_DECEL     = 1650.0
  OFFROAD_DECEL   = 9800.0
  OFFROAD_MAX     = 6800.0
  CENTRIFUGAL     = 0.42
  STEER_SPEED     = 2.75
  PLAYER_Z        = CAMERA_HEIGHT * CAMERA_DEPTH # カメラから自車までのワールドZ距離

  # ゲーム時間・スコアルール
  INITIAL_TIME     = 42.0
  EXTEND_TIME_1    = 30.0
  EXTEND_TIME_2    = 28.0
  STAGE_SEGS       = 2100
  FORK_START_SEG   = 1820
  CHECKPOINT_SEG   = 2075
  FORK_SPLIT_END   = 1.56
  FORK_DEPART_SEGS = 120

  # タイトル画面 UI ヒット領域 (game.rb と renderer.rb で共有)
  TITLE_BGM_RECT   = [350.0, 262.0, 580.0, 58.0].freeze
  TITLE_TRANS_RECT = [350.0, 324.0, 580.0, 36.0].freeze
  TITLE_START_RECT = [380.0, 412.0, 520.0, 64.0].freeze

  # 6エリアのステージ定義 (OutRun 式ピラミッド分岐: 1 -> 2 -> 3)
  # road_style: 0.0=海岸砂浜(右海), 1.0=高原芝生, 2.0=黄金牧草地, 3.0=赤土渓谷, 4.0=薄暮港湾(右海+ヘッドライト)
  STAGES = [
    {
      id: 0,
      code: "STAGE 1",
      name: "COCONUT BEACH",
      sub: "SUNLIT COASTAL HIGHWAY",
      tier: 0,
      difficulty: "START",
      score_mult: 1.0,
      traffic_count: 14,
      left_next: 1,
      right_next: 2,
      left_label: "ALPINE PASS",
      right_label: "SUNSET BAY",
      left_diff: "EASY",
      right_diff: "HARD",
      road_style: 0.0,
      coast_mode: 1.0,      # 1.0=右側海, 0.0=陸地
      headlight: 0.0,
      sun_pos: [0.76, 0.24],
      sun_intensity: 0.95,
      sky_top:     [0.14, 0.45, 0.88, 1.0],
      sky_mid:     [0.36, 0.72, 0.96, 1.0],
      sky_horizon: [0.80, 0.92, 0.98, 1.0],
      sun_color:   [1.00, 0.96, 0.82, 1.0],
      cloud_color: [1.00, 0.99, 0.97, 1.0],
      mtn_far:     [0.36, 0.56, 0.74, 1.0],
      mtn_near:    [0.24, 0.46, 0.56, 1.0],
      sea_color:   [0.06, 0.44, 0.68, 1.0],
      sea_deep:    [0.04, 0.28, 0.52, 1.0],
      fog_color:   [0.74, 0.88, 0.95, 1.0],
      grass_a:     [0.24, 0.66, 0.26, 1.0],
      grass_b:     [0.20, 0.58, 0.22, 1.0],
      sand_a:      [0.92, 0.84, 0.64, 1.0],
      sand_b:      [0.86, 0.78, 0.58, 1.0],
      road_a:      [0.35, 0.36, 0.39, 1.0],
      road_b:      [0.32, 0.33, 0.36, 1.0],
      curb_a:      [0.88, 0.20, 0.18, 1.0],
      curb_b:      [0.96, 0.95, 0.92, 1.0],
      lane_color:  [0.97, 0.96, 0.90, 1.0],
      sun_tint:    [1.00, 0.99, 0.96, 1.0]
    },
    {
      id: 1,
      code: "STAGE 2-L",
      name: "ALPINE PASS",
      sub: "FRESH MOUNTAIN BREEZE",
      tier: 1,
      difficulty: "EASY",
      score_mult: 1.2,
      traffic_count: 16,
      left_next: 3,
      right_next: 4,
      left_label: "OLD MILL VALLEY",
      right_label: "RED ROCK CANYON",
      left_diff: "EASY",
      right_diff: "NORMAL",
      road_style: 1.0,
      coast_mode: 0.0,
      headlight: 0.0,
      sun_pos: [0.30, 0.22],
      sun_intensity: 0.85,
      sky_top:     [0.10, 0.38, 0.82, 1.0],
      sky_mid:     [0.30, 0.66, 0.92, 1.0],
      sky_horizon: [0.76, 0.90, 0.94, 1.0],
      sun_color:   [1.00, 0.97, 0.88, 1.0],
      cloud_color: [0.99, 0.99, 0.99, 1.0],
      mtn_far:     [0.32, 0.50, 0.68, 1.0],
      mtn_near:    [0.18, 0.38, 0.36, 1.0],
      sea_color:   [0.16, 0.44, 0.52, 1.0],
      sea_deep:    [0.12, 0.34, 0.40, 1.0],
      fog_color:   [0.72, 0.86, 0.90, 1.0],
      grass_a:     [0.18, 0.55, 0.24, 1.0],
      grass_b:     [0.15, 0.48, 0.20, 1.0],
      sand_a:      [0.26, 0.52, 0.26, 1.0],
      sand_b:      [0.22, 0.46, 0.22, 1.0],
      road_a:      [0.33, 0.35, 0.38, 1.0],
      road_b:      [0.30, 0.32, 0.35, 1.0],
      curb_a:      [0.84, 0.24, 0.18, 1.0],
      curb_b:      [0.95, 0.94, 0.90, 1.0],
      lane_color:  [0.96, 0.96, 0.92, 1.0],
      sun_tint:    [0.98, 1.00, 0.97, 1.0]
    },
    {
      id: 2,
      code: "STAGE 2-R",
      name: "SUNSET BAY",
      sub: "GOLDEN HOUR COASTLINE",
      tier: 1,
      difficulty: "HARD",
      score_mult: 1.5,
      traffic_count: 17,
      left_next: 4,
      right_next: 5,
      left_label: "RED ROCK CANYON",
      right_label: "HARBOR TWILIGHT",
      left_diff: "NORMAL",
      right_diff: "HARD",
      road_style: 0.0,
      coast_mode: 1.0,
      headlight: 0.15,
      sun_pos: [0.70, 0.36],
      sun_intensity: 1.15,
      sky_top:     [0.18, 0.24, 0.54, 1.0],
      sky_mid:     [0.72, 0.42, 0.46, 1.0],
      sky_horizon: [0.98, 0.72, 0.44, 1.0],
      sun_color:   [1.00, 0.76, 0.36, 1.0],
      cloud_color: [1.00, 0.80, 0.62, 1.0],
      mtn_far:     [0.48, 0.34, 0.46, 1.0],
      mtn_near:    [0.32, 0.22, 0.34, 1.0],
      sea_color:   [0.26, 0.34, 0.50, 1.0],
      sea_deep:    [0.16, 0.20, 0.36, 1.0],
      fog_color:   [0.92, 0.68, 0.48, 1.0],
      grass_a:     [0.24, 0.46, 0.22, 1.0],
      grass_b:     [0.20, 0.40, 0.18, 1.0],
      sand_a:      [0.84, 0.66, 0.46, 1.0],
      sand_b:      [0.78, 0.60, 0.40, 1.0],
      road_a:      [0.34, 0.31, 0.35, 1.0],
      road_b:      [0.30, 0.28, 0.32, 1.0],
      curb_a:      [0.92, 0.28, 0.20, 1.0],
      curb_b:      [0.98, 0.88, 0.74, 1.0],
      lane_color:  [0.98, 0.88, 0.72, 1.0],
      sun_tint:    [1.00, 0.86, 0.72, 1.0]
    },
    {
      id: 3,
      code: "GOAL A",
      name: "OLD MILL VALLEY",
      sub: "GOLDEN WHEAT MEADOWS",
      tier: 2,
      difficulty: "EASY",
      score_mult: 1.3,
      traffic_count: 16,
      left_next: nil,
      right_next: nil,
      left_label: nil,
      right_label: nil,
      left_diff: nil,
      right_diff: nil,
      road_style: 2.0,
      coast_mode: 0.0,
      headlight: 0.0,
      sun_pos: [0.24, 0.28],
      sun_intensity: 0.90,
      sky_top:     [0.18, 0.48, 0.84, 1.0],
      sky_mid:     [0.48, 0.76, 0.94, 1.0],
      sky_horizon: [0.90, 0.92, 0.80, 1.0],
      sun_color:   [1.00, 0.94, 0.74, 1.0],
      cloud_color: [1.00, 0.98, 0.92, 1.0],
      mtn_far:     [0.46, 0.56, 0.54, 1.0],
      mtn_near:    [0.36, 0.46, 0.28, 1.0],
      sea_color:   [0.32, 0.52, 0.40, 1.0],
      sea_deep:    [0.24, 0.42, 0.30, 1.0],
      fog_color:   [0.86, 0.89, 0.78, 1.0],
      grass_a:     [0.74, 0.62, 0.24, 1.0],
      grass_b:     [0.66, 0.54, 0.20, 1.0],
      sand_a:      [0.42, 0.58, 0.26, 1.0],
      sand_b:      [0.36, 0.50, 0.22, 1.0],
      road_a:      [0.40, 0.37, 0.34, 1.0],
      road_b:      [0.36, 0.33, 0.30, 1.0],
      curb_a:      [0.78, 0.32, 0.20, 1.0],
      curb_b:      [0.95, 0.91, 0.82, 1.0],
      lane_color:  [0.98, 0.94, 0.82, 1.0],
      sun_tint:    [1.00, 0.96, 0.86, 1.0]
    },
    {
      id: 4,
      code: "GOAL B",
      name: "RED ROCK CANYON",
      sub: "SUNBAKED DESERT MESA",
      tier: 2,
      difficulty: "NORMAL",
      score_mult: 1.6,
      traffic_count: 18,
      left_next: nil,
      right_next: nil,
      left_label: nil,
      right_label: nil,
      left_diff: nil,
      right_diff: nil,
      road_style: 3.0,
      coast_mode: 0.0,
      headlight: 0.10,
      sun_pos: [0.62, 0.26],
      sun_intensity: 1.00,
      sky_top:     [0.14, 0.44, 0.74, 1.0],
      sky_mid:     [0.44, 0.72, 0.84, 1.0],
      sky_horizon: [0.95, 0.78, 0.58, 1.0],
      sun_color:   [1.00, 0.90, 0.66, 1.0],
      cloud_color: [1.00, 0.92, 0.82, 1.0],
      mtn_far:     [0.64, 0.42, 0.34, 1.0],
      mtn_near:    [0.56, 0.28, 0.20, 1.0],
      sea_color:   [0.54, 0.36, 0.26, 1.0],
      sea_deep:    [0.44, 0.28, 0.20, 1.0],
      fog_color:   [0.90, 0.74, 0.58, 1.0],
      grass_a:     [0.76, 0.46, 0.28, 1.0],
      grass_b:     [0.68, 0.40, 0.24, 1.0],
      sand_a:      [0.82, 0.54, 0.34, 1.0],
      sand_b:      [0.74, 0.48, 0.30, 1.0],
      road_a:      [0.38, 0.34, 0.33, 1.0],
      road_b:      [0.34, 0.30, 0.29, 1.0],
      curb_a:      [0.88, 0.26, 0.18, 1.0],
      curb_b:      [0.95, 0.88, 0.76, 1.0],
      lane_color:  [0.98, 0.82, 0.36, 1.0],
      sun_tint:    [1.00, 0.90, 0.78, 1.0]
    },
    {
      id: 5,
      code: "GOAL C",
      name: "HARBOR TWILIGHT",
      sub: "COASTAL LIGHTHOUSE BAY",
      tier: 2,
      difficulty: "HARD",
      score_mult: 2.0,
      traffic_count: 19,
      left_next: nil,
      right_next: nil,
      left_label: nil,
      right_label: nil,
      left_diff: nil,
      right_diff: nil,
      road_style: 4.0,
      coast_mode: 1.0,
      headlight: 0.95,
      sun_pos: [0.74, 0.41],
      sun_intensity: 0.65,
      sky_top:     [0.06, 0.11, 0.28, 1.0],
      sky_mid:     [0.18, 0.24, 0.48, 1.0],
      sky_horizon: [0.58, 0.42, 0.44, 1.0],
      sun_color:   [1.00, 0.66, 0.36, 1.0],
      cloud_color: [0.46, 0.42, 0.56, 1.0],
      mtn_far:     [0.14, 0.18, 0.34, 1.0],
      mtn_near:    [0.09, 0.12, 0.24, 1.0],
      sea_color:   [0.08, 0.15, 0.32, 1.0],
      sea_deep:    [0.04, 0.08, 0.20, 1.0],
      fog_color:   [0.24, 0.25, 0.38, 1.0],
      grass_a:     [0.11, 0.22, 0.18, 1.0],
      grass_b:     [0.09, 0.18, 0.15, 1.0],
      sand_a:      [0.32, 0.30, 0.32, 1.0],
      sand_b:      [0.28, 0.26, 0.28, 1.0],
      road_a:      [0.19, 0.20, 0.25, 1.0],
      road_b:      [0.16, 0.17, 0.22, 1.0],
      curb_a:      [0.86, 0.22, 0.22, 1.0],
      curb_b:      [0.88, 0.88, 0.90, 1.0],
      lane_color:  [0.95, 0.90, 0.72, 1.0],
      sun_tint:    [0.72, 0.78, 0.95, 1.0]
    }
  ].freeze
end
