# frozen_string_literal: true

module JellySlice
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

  BOARD_COLS = 9
  BOARD_ROWS = 15
  CELL_SIZE  = 40.0
  BOARD_W    = BOARD_COLS * CELL_SIZE # 360.0
  BOARD_H    = BOARD_ROWS * CELL_SIZE # 600.0
  BOARD_X    = 300.0
  BOARD_Y    = 68.0
  DANGER_Y   = BOARD_Y + CELL_SIZE * 2.0

  SUBDIV    = 2
  SUB_SIZE  = CELL_SIZE / SUBDIV.to_f # 20.0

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

  # 5色トロピカル・フルーツゼリーパレット（0..255、形状とは独立してランダム割り当て）
  JELLY_COLORS = [
    [255, 110, 165], # PEACH
    [60,  235, 185], # MINT
    [255, 200, 65],  # MANGO
    [175, 115, 255], # BERRY
    [70,  200, 255]  # SODA
  ]

  # オリジナル9種ゼリーピース定義（4マス基本7形＋3マス小L＋5マスU字アーチ）
  SHAPE_KINDS = [:bar, :cube, :tee, :skew_r, :skew_l, :hook_l, :hook_r, :corner, :arch]

  SHAPES = {
    bar: {
      cells: [[0, 0], [1, 0], [2, 0], [3, 0]],
      name: "BAR"
    },
    cube: {
      cells: [[0, 0], [1, 0], [0, 1], [1, 1]],
      name: "CUBE"
    },
    tee: {
      cells: [[1, 0], [0, 1], [1, 1], [2, 1]],
      name: "TEE"
    },
    skew_r: {
      cells: [[1, 0], [2, 0], [0, 1], [1, 1]],
      name: "ZIG"
    },
    skew_l: {
      cells: [[0, 0], [1, 0], [1, 1], [2, 1]],
      name: "ZAG"
    },
    hook_l: {
      cells: [[0, 0], [0, 1], [1, 1], [2, 1]],
      name: "LEFT"
    },
    hook_r: {
      cells: [[2, 0], [0, 1], [1, 1], [2, 1]],
      name: "RIGHT"
    },
    corner: {
      cells: [[0, 0], [0, 1], [1, 1]],
      name: "CORNER"
    },
    arch: {
      cells: [[0, 0], [2, 0], [0, 1], [1, 1], [2, 1]],
      name: "ARCH"
    }
  }
end
