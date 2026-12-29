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

  class TuningConfig
    def initialize
      @oversteer_gain    = 14.0
      @counter_gain      = 1.25
      @drift_trigger_deg = 24.0
      @yaw_damping_drift = 7.2
      @steer_power       = 24.0
      @tarmac_drift_lat  = 3.1
      @gravel_drift_lat  = 2.05
      @max_speed         = 840.0
      @show_vectors      = true
      @show_cpus         = true
      @show_ghost        = true
      @show_ghost_line   = true
      @show_pace_notes   = false
      @course_index      = 0
      @sound_enabled     = true
      @rumble_enabled    = true
      @preset_name       = :rally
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

    def sound_enabled; @sound_enabled; end
    def sound_enabled=(v); @sound_enabled = v ? true : false; end

    def rumble_enabled; @rumble_enabled; end
    def rumble_enabled=(v); @rumble_enabled = v ? true : false; end

    def preset_name; @preset_name; end

    def apply_preset(name)
      case name
      when :rally
        @oversteer_gain    = 14.0
        @counter_gain      = 1.25
        @drift_trigger_deg = 24.0
        @yaw_damping_drift = 7.2
        @steer_power       = 24.0
        @tarmac_drift_lat  = 3.1
        @gravel_drift_lat  = 2.05
        @max_speed         = 840.0
        @preset_name       = :rally
      when :wild
        @oversteer_gain    = 20.0
        @counter_gain      = 1.25
        @drift_trigger_deg = 18.0
        @yaw_damping_drift = 5.5
        @steer_power       = 24.0
        @tarmac_drift_lat  = 2.4
        @gravel_drift_lat  = 1.55
        @max_speed         = 960.0
        @preset_name       = :wild
      when :mild
        @oversteer_gain    = 9.8
        @counter_gain      = 1.35
        @drift_trigger_deg = 31.0
        @yaw_damping_drift = 8.6
        @steer_power       = 25.0
        @tarmac_drift_lat  = 3.8
        @gravel_drift_lat  = 2.55
        @max_speed         = 640.0
        @preset_name       = :mild
      else
        raise ArgumentError, "Unknown preset: #{name.inspect}"
      end
    end
  end
end
