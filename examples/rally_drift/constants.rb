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
  SURFACE_OFFROAD = :offroad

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
    offroad: {
      accel_mul: 0.60,
      grip_lat: 3.8,
      oversteer_mul: 1.30,
      trigger_mul: 0.60,
      drag: 1.55,
      speed_mul: 0.56
    }
  }.freeze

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
