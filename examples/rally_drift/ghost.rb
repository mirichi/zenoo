# frozen_string_literal: true

module RallyDrift
  MAX_GHOST_FRAMES = 10800

  class GhostSystem
    def initialize
      @rec_x   = Array.new(MAX_GHOST_FRAMES, 0.0)
      @rec_y   = Array.new(MAX_GHOST_FRAMES, 0.0)
      @rec_h   = Array.new(MAX_GHOST_FRAMES, 0.0)
      @rec_w   = Array.new(MAX_GHOST_FRAMES, 0.0)
      @rec_len = 0

      @best_x          = Array.new(MAX_GHOST_FRAMES, 0.0)
      @best_y          = Array.new(MAX_GHOST_FRAMES, 0.0)
      @best_h          = Array.new(MAX_GHOST_FRAMES, 0.0)
      @best_w          = Array.new(MAX_GHOST_FRAMES, 0.0)
      @best_len        = 0
      @best_lap_frames = nil

      @play_active = false
      @play_x      = 0.0
      @play_y      = 0.0
      @play_h      = 0.0
      @play_w      = 0.0
    end

    def has_best?; @best_len > 0; end
    def best_len; @best_len; end
    def best_lap_frames; @best_lap_frames; end
    def rec_len; @rec_len; end

    def play_active?; @play_active; end
    def play_x; @play_x; end
    def play_y; @play_y; end
    def play_h; @play_h; end
    def play_w; @play_w; end

    def record_frame(car)
      return if @rec_len >= MAX_GHOST_FRAMES
      idx = @rec_len
      @rec_x[idx] = car.x
      @rec_y[idx] = car.y
      @rec_h[idx] = car.heading
      @rec_w[idx] = car.front_wheel_angle
      @rec_len += 1
    end

    def on_lap_complete(lap_frames, is_best)
      if (is_best || @best_len == 0) && @rec_len > 0
        len = @rec_len
        i = 0
        while i < len
          @best_x[i] = @rec_x[i]
          @best_y[i] = @rec_y[i]
          @best_h[i] = @rec_h[i]
          @best_w[i] = @rec_w[i]
          i += 1
        end
        @best_len        = len
        @best_lap_frames = lap_frames
      end
      reset_recording
    end

    def reset_recording
      @rec_len = 0
    end

    def clear_best
      @best_len        = 0
      @best_lap_frames = nil
      @play_active     = false
    end

    def update_playback(lap_frames, enabled)
      if !enabled || @best_len == 0
        @play_active = false
        return
      end
      idx = lap_frames.to_i
      idx = 0 if idx < 0
      idx = @best_len - 1 if idx >= @best_len
      @play_active = true
      @play_x = @best_x[idx]
      @play_y = @best_y[idx]
      @play_h = @best_h[idx]
      @play_w = @best_w[idx]
    end
  end
end
