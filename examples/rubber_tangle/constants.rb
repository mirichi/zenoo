# frozen_string_literal: true

module RubberTangle
  SCREEN_W = 1280
  SCREEN_H = 720

  # パズルボード領域（中央配置）
  BOARD_X = 270.0
  BOARD_Y = 58.0
  BOARD_W = 740.0
  BOARD_H = 604.0

  TOP_RAIL_Y    = 128.0
  BOTTOM_RAIL_Y = 586.0

  # 3D 物理パラメータ（単位: 論理px、Zはボード面からの高さ）
  NODES_PER_ROPE  = 18
  SEGMENTS_COUNT  = NODES_PER_ROPE - 1
  ROPE_RADIUS     = 12.0
  COLLIDE_DIST    = ROPE_RADIUS * 2.0
  COLLIDE_DIST_SQ = COLLIDE_DIST * COLLIDE_DIST
  FLOOR_Z         = 14.0
  ANCHOR_Z        = 15.0
  PIN_PICK_RADIUS = 38.0
  SOCKET_SNAP_R   = 54.0

  SUBSTEPS        = 6
  SOLVER_ITERS    = 4
  SUB_DT          = (1.0 / 60.0) / SUBSTEPS.to_f
  GRAVITY_Z       = -3800.0
  DRAG_BUOYANCY_Z = 0.0
  DAMPING         = 0.970
  DRAG_DAMPING    = 0.910

  # すり抜け絶対防止のための1サブステップ移動上限 (< COLLIDE_DIST * 0.25)
  MAX_NODE_STEP    = 5.4
  MAX_PIN_STEP     = 6.2
  MAX_TENSION_CORR = 3.0

  # ゴムの自然長比率（短めにして強い張力でシュパッと素早く縮むゴム感を出す）
  REST_LEN_RATIO  = 0.76
  # 伸び方向の弾性（小さいほど手放した瞬間に素早く力強く縮む。ドラッグ持ち上げ中は別コンプライアンスで柔軟に跨ぐ）
  STRETCH_COMPLIANCE      = 0.000045
  DRAG_STRETCH_COMPLIANCE = 0.001600
  COMPRESS_COMPLIANCE     = 0.000020
  BEND_COMPLIANCE         = 0.001800

  # 2.5D 投影係数（真上寄りの視差にして多段重なり時の見かけの交差ズレを防止し、影と明度差で立体感を表現）
  PROJ_Y_PER_Z      = 0.10
  SHADOW_DX_PER_Z   = 0.28
  SHADOW_DY_PER_Z   = 0.34

  # 鮮やかなゴム紐カラーパレット（8色: base, dark_rim, bright_core, specular, name）
  ROPE_PALETTE = [
    # 0: コーラルレッド
    [[238, 68, 84],   [108, 20, 34],  [255, 122, 132], [255, 220, 225]],
    # 1: サニーイエロー
    [[245, 192, 36],  [120, 82, 10],  [255, 228, 96],  [255, 250, 210]],
    # 2: ミントシアン
    [[36, 198, 186],  [12, 86, 84],   [106, 238, 226], [218, 255, 252]],
    # 3: ロイヤルブルー
    [[64, 126, 246],  [20, 48, 122],  [124, 176, 255], [218, 236, 255]],
    # 4: キャンディパープル
    [[174, 88, 242],  [74, 28, 118],  [212, 146, 255], [244, 224, 255]],
    # 5: ライムグリーン
    [[108, 214, 66],  [40, 96, 20],   [164, 242, 118], [232, 255, 214]],
    # 6: タンジェリンオレンジ
    [[248, 126, 42],  [118, 48, 10],  [255, 174, 102], [255, 234, 208]],
    # 7: ホットピンク
    [[242, 84, 176],  [112, 24, 76],  [255, 146, 212], [255, 224, 244]]
  ]

  # ステージ進行定義: [紐の本数(上ピン数), 下のソケット穴数, 絡め手数, 最低交差数]
  # Stage 1 は「上に3本、下に4穴」の基本構成から始まり、徐々に本数と絡まりが増えていく
  STAGE_SPECS = [
    [3, 4,  3, 2], # Stage 1 : 上3本・下4穴（入門）
    [3, 4,  5, 3], # Stage 2 : 上3本・下4穴（ひねり増加）
    [4, 5,  5, 3], # Stage 3 : 上4本・下5穴
    [4, 5,  7, 4], # Stage 4 : 上4本・下5穴（しっかり絡まる）
    [5, 6,  7, 5], # Stage 5 : 上5本・下6穴
    [5, 7, 10, 6], # Stage 6 : 上5本・下7穴（空き穴2つ）
    [6, 7, 10, 7], # Stage 7 : 上6本・下7穴
    [6, 8, 13, 8], # Stage 8 : 上6本・下8穴
    [7, 8, 13, 9], # Stage 9 : 上7本・下8穴
    [7, 9, 16, 10], # Stage 10: 上7本・下9穴
    [8, 9, 16, 11], # Stage 11: 上8本・下9穴
    [8, 10, 20, 13] # Stage 12: 上8本・下10穴
  ]
end
