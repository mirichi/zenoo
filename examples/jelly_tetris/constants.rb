# frozen_string_literal: true

module JellyTetris
  # 軟体物理プリセット（Spinel AOT で sp_float 推論させるため Hash ではなく専用クラス）
  class JellyPreset
    def key; @key; end
    def label; @label; end
    def short_label; @short_label; end
    def desc; @desc; end
    def struct_comp; @struct_comp; end
    def shear_comp; @shear_comp; end
    def bend_comp; @bend_comp; end
    def area_comp; @area_comp; end
    def friction; @friction; end
    def damping; @damping; end

    def initialize(key, label, short_label, desc,
                   struct_comp, shear_comp, bend_comp, area_comp, friction, damping)
      @key         = key
      @label       = label
      @short_label = short_label
      @desc        = desc
      @struct_comp = struct_comp.to_f
      @shear_comp  = shear_comp.to_f
      @bend_comp   = bend_comp.to_f
      @area_comp   = area_comp.to_f
      @friction    = friction.to_f
      @damping     = damping.to_f
    end
  end

  SCREEN_W = 960
  SCREEN_H = 720

  BOARD_COLS = 10
  BOARD_ROWS = 18
  CELL_SIZE  = 34.0
  BOARD_W    = BOARD_COLS * CELL_SIZE # 340.0
  BOARD_H    = BOARD_ROWS * CELL_SIZE # 612.0
  BOARD_X    = 310.0
  BOARD_Y    = 64.0
  DANGER_Y   = BOARD_Y + CELL_SIZE * 2.0

  SUBDIV    = 2
  SUB_SIZE  = CELL_SIZE / SUBDIV.to_f # 17.0

  DT_FRAME         = 1.0 / 60.0
  SUBSTEPS         = 4
  CONSTRAINT_ITERS = 3
  SUB_DT           = DT_FRAME / SUBSTEPS.to_f

  GRAVITY     = 680.0
  SKIN_RADIUS = 1.0
  MAX_SPEED   = 1100.0

  # 軟体プリセット ([1] SOFT / [2] JELLY / [3] GUMMY)
  PRESETS = [
    JellyPreset.new(
      :soft,
      "SOFT PUDDING",
      "SOFT",
      "Super squishy! Squeeze & bend",
      0.000018, 0.00090, 0.0095, 0.0000008, 0.025, 0.996
    ),
    JellyPreset.new(
      :jelly,
      "CLASSIC JELLY",
      "JELLY",
      "Bouncy fruit jelly balance",
      0.000012, 0.00026, 0.0022, 0.0000006, 0.05, 0.9945
    ),
    JellyPreset.new(
      :gummy,
      "FIRM GUMMY",
      "GUMMY",
      "Snappy & firm chewy gummy",
      0.000006, 0.000065, 0.00045, 0.0000004, 0.10, 0.993
    )
  ]

  DEFAULT_PRESET_INDEX = 0

  # ライン判定・消去パラメータ
  SAMPLE_COLS            = 36
  SAMPLE_ROWS_PER_LINE   = 2
  LINE_FILL_INTERVAL     = 3
  LINE_CLEAR_THRESHOLD   = 0.84
  LINE_CLEAR_HOLD_FRAMES = 18

  # ゲーム進行
  LOCK_FRAMES_NORMAL     = 32
  LOCK_FRAMES_HARD_DROP  = 14
  LOCK_FRAMES_MAX        = 110
  DANGER_FRAMES_LIMIT    = 90

  # 7種テトリミノ定義（フルーツゼリーカラー 0..255）
  SHAPE_KINDS = [:I, :O, :T, :S, :Z, :J, :L]

  SHAPES = {
    I: {
      cells: [[0, 0], [1, 0], [2, 0], [3, 0]],
      color: [55, 225, 255],
      name: "SODA"
    },
    O: {
      cells: [[0, 0], [1, 0], [0, 1], [1, 1]],
      color: [255, 220, 60],
      name: "LEMON"
    },
    T: {
      cells: [[1, 0], [0, 1], [1, 1], [2, 1]],
      color: [200, 95, 255],
      name: "GRAPE"
    },
    S: {
      cells: [[1, 0], [2, 0], [0, 1], [1, 1]],
      color: [80, 235, 130],
      name: "MELON"
    },
    Z: {
      cells: [[0, 0], [1, 0], [1, 1], [2, 1]],
      color: [255, 85, 115],
      name: "BERRY"
    },
    J: {
      cells: [[0, 0], [0, 1], [1, 1], [2, 1]],
      color: [85, 145, 255],
      name: "BLUE"
    },
    L: {
      cells: [[2, 0], [0, 1], [1, 1], [2, 1]],
      color: [255, 155, 55],
      name: "ORANGE"
    }
  }
end
