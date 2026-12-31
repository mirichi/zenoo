# frozen_string_literal: true

module RallyDrift
  SCREEN_W = 1280
  SCREEN_H = 720
  WORLD_W  = 4200.0
  WORLD_H  = 3000.0

  DT      = 1.0 / 60.0
  RAD2DEG = 180.0 / Math::PI
  DEG2RAD = Math::PI / 180.0

  BARRIER_MARGIN = 115.0
  RACE_LAPS      = 3

  SURFACE_TARMAC  = :tarmac
  SURFACE_GRAVEL  = :gravel
  SURFACE_WET     = :wet
  SURFACE_MUD     = :mud
  SURFACE_SNOW    = :snow
  SURFACE_OFFROAD = :offroad

  # ゴースト操作状態コード（走行ライン色分け用）
  ACTION_COAST     = 0
  ACTION_ACCEL     = 1
  ACTION_BRAKE     = 2
  ACTION_DRIFT     = 3
  ACTION_HANDBRAKE = 4

  SURFACE_PARAMS = {
    tarmac: {
      accel_mul: 1.00,
      grip_lat: 11.4,
      oversteer_mul: 0.90,
      trigger_mul: 1.00,
      drag: 0.18,
      speed_mul: 1.00
    },
    gravel: {
      accel_mul: 0.92,
      grip_lat: 6.6,
      oversteer_mul: 1.20,
      trigger_mul: 0.68,
      drag: 0.28,
      speed_mul: 0.91
    },
    wet: {
      accel_mul: 0.94,
      grip_lat: 7.4,
      oversteer_mul: 1.15,
      trigger_mul: 0.76,
      drag: 0.22,
      speed_mul: 0.95
    },
    mud: {
      accel_mul: 0.84,
      grip_lat: 5.0,
      oversteer_mul: 1.28,
      trigger_mul: 0.62,
      drag: 0.44,
      speed_mul: 0.83
    },
    snow: {
      accel_mul: 0.88,
      grip_lat: 4.4,
      oversteer_mul: 1.32,
      trigger_mul: 0.56,
      drag: 0.24,
      speed_mul: 0.88
    },
    offroad: {
      accel_mul: 0.60,
      grip_lat: 3.8,
      oversteer_mul: 1.30,
      trigger_mul: 0.60,
      drag: 1.55,
      speed_mul: 0.56
    }
  }.freeze

  SURFACE_VISUALS = {
    tarmac: {
      edge: [48.0, 52.0, 60.0],
      center: [68.0, 72.0, 80.0],
      verge: [106.0, 108.0, 82.0],
      accent: [90, 175, 245],
      map: [132, 146, 168],
      label: "TARMAC"
    },
    gravel: {
      edge: [138.0, 102.0, 66.0],
      center: [178.0, 136.0, 88.0],
      verge: [128.0, 96.0, 64.0],
      accent: [225, 160, 72],
      map: [206, 152, 86],
      label: "GRAVEL"
    },
    wet: {
      edge: [34.0, 44.0, 58.0],
      center: [52.0, 66.0, 84.0],
      verge: [78.0, 92.0, 88.0],
      accent: [98, 198, 248],
      map: [88, 168, 224],
      label: "WET"
    },
    mud: {
      edge: [76.0, 54.0, 36.0],
      center: [104.0, 74.0, 48.0],
      verge: [86.0, 72.0, 50.0],
      accent: [178, 118, 66],
      map: [148, 102, 62],
      label: "MUD"
    },
    snow: {
      edge: [188.0, 206.0, 224.0],
      center: [228.0, 238.0, 248.0],
      verge: [162.0, 184.0, 206.0],
      accent: [190, 232, 255],
      map: [215, 234, 250],
      label: "SNOW"
    },
    offroad: {
      edge: [80.0, 72.0, 52.0],
      center: [92.0, 82.0, 58.0],
      verge: [80.0, 72.0, 52.0],
      accent: [195, 95, 65],
      map: [160, 96, 72],
      label: "OFFROAD"
    }
  }.freeze

  def self.action_color(act)
    case act
    when ACTION_ACCEL     then [62, 232, 118]
    when ACTION_BRAKE     then [250, 68, 68]
    when ACTION_DRIFT     then [255, 192, 48]
    when ACTION_HANDBRAKE then [220, 88, 255]
    else                       [140, 215, 240]
    end
  end

  def self.clamp(val, min_v, max_v)
    return min_v if val < min_v
    return max_v if val > max_v
    val
  end

  def self.lerp(a, b, t)
    a + (b - a) * t
  end

  def self.wrap_angle(rad)
    two_pi = Math::PI * 2.0
    a = rad
    a -= two_pi while a > Math::PI
    a += two_pi while a < -Math::PI
    a
  end

  def self.format_time(frames)
    total_sec = frames.to_f / 60.0
    mins = (total_sec / 60.0).floor
    secs = (total_sec - mins * 60.0).floor
    cs   = ((total_sec - total_sec.floor) * 100.0).floor
    format("%02d:%02d.%02d", mins, secs, cs)
  end

  def self.format_delta(delta_frames)
    sec = delta_frames.to_f / 60.0
    format("%+.2fs", sec)
  end

  class CarSpec
    def initialize(
      id, name, subtitle,
      body_color, stripe_color, wing_color,
      oversteer_gain, counter_gain, drift_trigger_deg,
      yaw_damping_drift, steer_power,
      tarmac_drift_lat, gravel_drift_lat, max_speed,
      stat_speed, stat_drift, stat_stability
    )
      @id                = id
      @name              = name
      @subtitle          = subtitle
      @body_color        = body_color
      @stripe_color      = stripe_color
      @wing_color        = wing_color
      @oversteer_gain    = oversteer_gain.to_f
      @counter_gain      = counter_gain.to_f
      @drift_trigger_deg = drift_trigger_deg.to_f
      @yaw_damping_drift = yaw_damping_drift.to_f
      @steer_power       = steer_power.to_f
      @tarmac_drift_lat  = tarmac_drift_lat.to_f
      @gravel_drift_lat  = gravel_drift_lat.to_f
      @max_speed         = max_speed.to_f
      @stat_speed        = stat_speed
      @stat_drift        = stat_drift
      @stat_stability    = stat_stability
    end

    def id; @id; end
    def name; @name; end
    def subtitle; @subtitle; end
    def body_color; @body_color; end
    def stripe_color; @stripe_color; end
    def wing_color; @wing_color; end
    def oversteer_gain; @oversteer_gain; end
    def counter_gain; @counter_gain; end
    def drift_trigger_deg; @drift_trigger_deg; end
    def yaw_damping_drift; @yaw_damping_drift; end
    def steer_power; @steer_power; end
    def tarmac_drift_lat; @tarmac_drift_lat; end
    def gravel_drift_lat; @gravel_drift_lat; end
    def max_speed; @max_speed; end
    def stat_speed; @stat_speed; end
    def stat_drift; @stat_drift; end
    def stat_stability; @stat_stability; end
  end

  CAR_TYPES = [
    CarSpec.new(
      :mild, "MILD", "STABLE GRIP",
      [36, 172, 118], [245, 250, 248], [245, 250, 248],
      10.5, 1.40, 29.0, 8.6, 26.0, 3.9, 2.65, 780.0,
      76, 62, 95
    ),
    CarSpec.new(
      :rally, "RALLY", "ALL-ROUNDER",
      [32, 92, 205], [250, 208, 48], [250, 208, 48],
      14.0, 1.25, 24.0, 7.2, 24.5, 3.1, 2.05, 850.0,
      86, 82, 80
    ),
    CarSpec.new(
      :wild, "WILD", "PRO DRIFT",
      [142, 48, 224], [255, 224, 56], [255, 224, 56],
      18.5, 1.25, 19.0, 5.8, 25.0, 2.5, 1.65, 920.0,
      98, 98, 56
    )
  ].freeze

  class TuningConfig
    def initialize
      @oversteer_gain    = 14.0
      @counter_gain      = 1.25
      @drift_trigger_deg = 24.0
      @yaw_damping_drift = 7.2
      @steer_power       = 24.5
      @tarmac_drift_lat  = 3.1
      @gravel_drift_lat  = 2.05
      @max_speed         = 850.0
      @show_vectors      = false
      @show_cpus         = true
      @show_ghost        = true
      @show_ghost_line   = true
      @show_pace_notes   = false
      @course_index      = 0
      @car_type_index    = 1
      @game_mode         = :championship
      @sound_enabled     = true
      @rumble_enabled    = true
      @preset_name       = :rally
      apply_car_type(1)
    end

    def oversteer_gain; @oversteer_gain; end
    def oversteer_gain=(v); @oversteer_gain = v.to_f; end

    def counter_gain; @counter_gain; end
    def counter_gain=(v); @counter_gain = v.to_f; end

    def drift_trigger_deg; @drift_trigger_deg; end
    def drift_trigger_deg=(v); @drift_trigger_deg = v.to_f; end

    def yaw_damping_drift; @yaw_damping_drift; end
    def yaw_damping_drift=(v); @yaw_damping_drift = v.to_f; end

    def steer_power; @steer_power; end
    def steer_power=(v); @steer_power = v.to_f; end

    def tarmac_drift_lat; @tarmac_drift_lat; end
    def tarmac_drift_lat=(v); @tarmac_drift_lat = v.to_f; end

    def gravel_drift_lat; @gravel_drift_lat; end
    def gravel_drift_lat=(v); @gravel_drift_lat = v.to_f; end

    def max_speed; @max_speed; end
    def max_speed=(v); @max_speed = v.to_f; end

    def show_vectors; @show_vectors; end
    def show_vectors=(v); @show_vectors = v ? true : false; end

    def show_cpus; @show_cpus; end
    def show_cpus=(v); @show_cpus = v ? true : false; end

    def show_ghost; @show_ghost; end
    def show_ghost=(v); @show_ghost = v ? true : false; end

    def show_ghost_line; @show_ghost_line; end
    def show_ghost_line=(v); @show_ghost_line = v ? true : false; end

    def show_pace_notes; @show_pace_notes; end
    def show_pace_notes=(v); @show_pace_notes = v ? true : false; end

    def course_index; @course_index; end
    def course_index=(v); @course_index = v.to_i; end

    def car_type_index; @car_type_index; end
    def car_spec; CAR_TYPES[@car_type_index]; end

    def game_mode; @game_mode; end
    def game_mode=(v); @game_mode = v; end

    def body_color; CAR_TYPES[@car_type_index].body_color; end
    def stripe_color; CAR_TYPES[@car_type_index].stripe_color; end
    def wing_color; CAR_TYPES[@car_type_index].wing_color; end

    def sound_enabled; @sound_enabled; end
    def sound_enabled=(v); @sound_enabled = v ? true : false; end

    def rumble_enabled; @rumble_enabled; end
    def rumble_enabled=(v); @rumble_enabled = v ? true : false; end

    def preset_name; @preset_name; end

    def apply_car_type(idx)
      i = idx.to_i
      i = 0 if i < 0
      i = CAR_TYPES.length - 1 if i >= CAR_TYPES.length
      @car_type_index    = i
      spec               = CAR_TYPES[i]
      @oversteer_gain    = spec.oversteer_gain
      @counter_gain      = spec.counter_gain
      @drift_trigger_deg = spec.drift_trigger_deg
      @yaw_damping_drift = spec.yaw_damping_drift
      @steer_power       = spec.steer_power
      @tarmac_drift_lat  = spec.tarmac_drift_lat
      @gravel_drift_lat  = spec.gravel_drift_lat
      @max_speed         = spec.max_speed
      @preset_name       = spec.id
    end

    def apply_preset(name)
      case name
      when :mild  then apply_car_type(0)
      when :rally then apply_car_type(1)
      when :wild  then apply_car_type(2)
      else
        raise ArgumentError, "Unknown preset: #{name.inspect}"
      end
    end
  end
end
