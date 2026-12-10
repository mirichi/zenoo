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
  KMH_PER_WORLD   = 293.0 / MAX_SPEED_HI
  ACCEL_LO        = 5400.0
  ACCEL_HI        = 3850.0
  BRAKE_DECEL     = 13500.0
  COAST_DECEL     = 1550.0
  OFFROAD_DECEL   = 8200.0
  OFFROAD_MAX     = 7600.0
  CENTRIFUGAL     = 0.36
  STEER_SPEED     = 2.65
  PLAYER_Z        = CAMERA_HEIGHT * CAMERA_DEPTH # カメラから自車までのワールドZ距離

  # ゲーム時間・スコアルール
  INITIAL_TIME    = 65.0
  EXTEND_TIME     = 30.0
  STAGE_SEGS       = 420
  FORK_START_SEG   = 305
  CHECKPOINT_SEG   = 412
  FORK_SPLIT_END   = 1.56
  FORK_DEPART_SEGS = 75

  # 6エリアのステージ定義 (OutRun 式ピラミッド分岐: 1 -> 2 -> 3)
  # road_style: 0.0=海岸砂浜(右海), 1.0=高原芝生, 2.0=黄金牧草地, 3.0=赤土渓谷, 4.0=薄暮港湾(右海+ヘッドライト)
  STAGES = [
    {
      id: 0,
      code: "STAGE 1",
      name: "COCONUT BEACH",
      sub: "SUNLIT COASTAL HIGHWAY",
      tier: 0,
      left_next: 1,
      right_next: 2,
      left_label: "ALPINE PASS",
      right_label: "SUNSET BAY",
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
      left_next: 3,
      right_next: 4,
      left_label: "OLD MILL VALLEY",
      right_label: "RED ROCK CANYON",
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
      left_next: 4,
      right_next: 5,
      left_label: "RED ROCK CANYON",
      right_label: "HARBOR TWILIGHT",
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
      left_next: nil,
      right_next: nil,
      left_label: nil,
      right_label: nil,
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
      left_next: nil,
      right_next: nil,
      left_label: nil,
      right_label: nil,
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
      left_next: nil,
      right_next: nil,
      left_label: nil,
      right_label: nil,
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

  # ============================================================================
  # FM (YM2151) オリジナル BGM 3曲 (爽快アーケード・ドライブサウンド)
  # ============================================================================
  BGM_TRACKS = [
    {
      title: "1. BREEZE HIGHWAY",
      sub: "SUNNY COASTAL POP",
      mml: <<~MML
        A t136 @synth_brass pC v13 q7 o4 l8 e4 g4 a4. b8 >c4 <b8a8 g4 e4 | f4. g8 a4 >c4 <b4. a8 g4 r4 L >c4. <b8 a4 g4 e4 g8a8 g4 r4 | f4 g4 a4 >c4 <b4. a8 g4 r4 | e4. g8 a4 b4 >c4 d4 c4 <b4 | a4. g8 f4 g4 e1
        B t136 @epiano pL v10 q7 o4 l8 r1 r1 L [c e g >c<]2 [<a >c e a<]2 | [<f a >c f<]2 [<g b >d g<]2 | [c e g >c<]2 [<a >c e a<]2 | [<f a >c f<]2 [<g b >d g<]2
        C t136 @slap_bass pC v14 q6 o2 l8 c4 g4 c4 g4 | f4 >c4< g4 >d4 L [c8>c8<c8>c8<]2 [<a8>a8<a8>a8<]2 | [f8>f8<f8>f8<]2 [g8>g8<g8>g8<]2 | [c8>c8<c8>c8<]2 [<a8>a8<a8>a8<]2 | [f8>f8<f8>f8<]2 [g8>g8<g8>g8<]2
        D t136 @lead_saw pR v11 q7 o5 l8 r1 r1 L e4. d8 c4 <b4 a4 >c8<b8 a4 r4 | a4 b4 >c4 e4 d4. c8 <b4 r4 | g4. a8 b4 >d4 e4 f4 e4 d4 | c4. <b8 a4 b4 g1
        E t136 @kick pC v15 q6 o2 l4 c c c c | c c c8c8 c4 L [c c c c]4 [c c c c]4
        H t136 @hihat pR v11 q5 o5 l8 [c c pC @snare c pR @hihat c]2 [c c pC @snare c pR @hihat c]2 L [[c c pC @snare c pR @hihat c]2]4
      MML
    },
    {
      title: "2. SUNSET BOULEVARD",
      sub: "MELLOW FUSION CRUISE",
      mml: <<~MML
        A t124 @epiano pC v13 q7 o4 l8 r2. g8a8 b4 >d4 c4 <b4 | a4. g8 e2 L d4 e8g8 a4. g8 e4 d4 c4 r4 | f4 g8a8 g4 e4 d4. e8 c4 r4 | a4 >c4 d4. c8 <b4 g4 e4 r4 | f4. g8 a4 b4 >c2 <b2
        B t124 @strings pL v9 q7 o4 l1 c1 | <a1 L f1 | g1 | e1 | f2 g2
        C t124 @fm_bass pC v14 q7 o2 l8 c4. g8 >c4< g4 | a4. e8 a4 r4 L f4. >c8< f4 c4 | g4. >d8< g4 d4 | e4. b8 e4 b4 | f4 >c4< g4 >d4
        D t124 @bell pR v10 q7 o5 l8 r1 r1 L r4 c8e8 g4 r4 | r4 d8f8 e4 r4 | r4 e8g8 b4 r4 | r4 f8a8 g4 r4
        E t124 @kick pC v14 q6 o2 l4 c r8c8 c r4 | c r8c8 c r4 L [c r8c8 c r8c8]4
        H t124 @hihat pR v10 q5 o5 l8 [c c pC @snare c pR @hihat c c]2 L [[c c pC @snare c pR @hihat c c]1]4
      MML
    },
    {
      title: "3. COASTLINE EXPRESS",
      sub: "TURBO WINDING DRIVE",
      mml: <<~MML
        A t148 @lead_saw pC v14 q7 o4 l8 a4 >c8d8 e4 d8c8 <b4 >d8e8 g4 e4 L a4. g8 e4 d4 c4 d8e8 d4 <b4 | a4 >c4 d4 e4 g4. e8 d4 r4 | f4. e8 d4 c4 <b4 >d4 e4 g4 | a4. g8 e4 d4 c4 <b4 a4 r4
        B t148 @synth_brass pL v11 q6 o4 l4 r1 r1 L a2 g2 | f2 g2 | f2 g2 | a2 e2
        C t148 @slap_bass pC v14 q6 o2 l8 a r a r g r g r | f r f r e r e r L [a8>a8<a8>a8<]2 [g8>g8<g8>g8<]2 | [f8>f8<f8>f8<]2 [g8>g8<g8>g8<]2 | [f8>f8<f8>f8<]2 [e8>e8<e8>e8<]2 | [a8>a8<a8>a8<]2 [e8>e8<e8>e8<]2
        D t148 @organ pR v10 q7 o3 l2 a g | f e L a g | f g | f e | a e
        E t148 @kick pC v15 q6 o2 l4 c c c c | c c c8c8 c4 L [c c c c]4 [c c c c]4
        H t148 @hihat pR v12 q5 o5 l8 [c c pC @snare c pR @hihat c]4 L [[c c pC @snare c pR @hihat c]2]4
      MML
    }
  ].freeze
end
