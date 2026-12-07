# frozen_string_literal: true

module Zenoo
  module FM
    # YM2151 (OPM) 定番プリセット音色集
    module Presets
      NAMES = [
        :fm_bass,
        :slap_bass,
        :epiano,
        :synth_brass,
        :lead_saw,
        :bell,
        :organ,
        :marimba,
        :strings,
        :kick,
        :snare,
        :hihat,
        :coin,
        :laser,
        :explosion
      ].freeze

      @cache = nil

      class << self
        def names
          NAMES
        end

        # 指定した名前のプリセット音色（複製）を返す
        def get(name)
          sym = name.to_sym
          build_all unless @cache
          patch = @cache[sym]
          unless patch
            raise ArgumentError, "Unknown FM preset: #{name.inspect}"
          end
          patch.clone_patch
        end

        private

        def build_all
          @cache = {
            fm_bass: Patch.new(
              name: "FM Bass",
              alg: 4, fb: 5, pan: :center,
              operators: [
                { ar: 31, d1r: 14, d2r: 4, rr: 8, d1l: 5, tl: 18, ks: 1, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 7,  d2r: 2, rr: 7, d1l: 2, tl: 0,  ks: 0, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 16, d2r: 5, rr: 8, d1l: 6, tl: 26, ks: 1, mul: 2, dt1: 2, dt2: 0 },
                { ar: 31, d1r: 8,  d2r: 3, rr: 7, d1l: 2, tl: 6,  ks: 0, mul: 1, dt1: 6, dt2: 0 }
              ]
            ),
            slap_bass: Patch.new(
              name: "Slap Bass",
              alg: 4, fb: 6, pan: :center,
              operators: [
                { ar: 31, d1r: 20, d2r: 6, rr: 9, d1l: 10, tl: 12, ks: 2, mul: 2, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 9,  d2r: 3, rr: 8, d1l: 3,  tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 22, d2r: 8, rr: 9, d1l: 12, tl: 18, ks: 2, mul: 5, dt1: 1, dt2: 0 },
                { ar: 31, d1r: 10, d2r: 4, rr: 8, d1l: 4,  tl: 4,  ks: 1, mul: 1, dt1: 5, dt2: 0 }
              ]
            ),
            epiano: Patch.new(
              name: "FM E.Piano",
              alg: 4, fb: 2, pan: :center,
              operators: [
                { ar: 31, d1r: 17, d2r: 6, rr: 7, d1l: 13, tl: 36, ks: 2, mul: 14, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 6,  d2r: 3, rr: 6, d1l: 3,  tl: 6,  ks: 1, mul: 1,  dt1: 2, dt2: 0 },
                { ar: 31, d1r: 10, d2r: 4, rr: 7, d1l: 5,  tl: 24, ks: 1, mul: 1,  dt1: 0, dt2: 0 },
                { ar: 31, d1r: 5,  d2r: 3, rr: 6, d1l: 2,  tl: 0,  ks: 1, mul: 1,  dt1: 6, dt2: 0 }
              ]
            ),
            synth_brass: Patch.new(
              name: "Synth Brass",
              alg: 4, fb: 6, pan: :center,
              operators: [
                { ar: 23, d1r: 7, d2r: 2, rr: 7, d1l: 2, tl: 16, ks: 1, mul: 1, dt1: 2, dt2: 0 },
                { ar: 28, d1r: 5, d2r: 1, rr: 7, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 2, dt2: 0 },
                { ar: 21, d1r: 8, d2r: 2, rr: 7, d1l: 3, tl: 20, ks: 1, mul: 1, dt1: 6, dt2: 0 },
                { ar: 27, d1r: 5, d2r: 1, rr: 7, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 6, dt2: 0 }
              ]
            ),
            lead_saw: Patch.new(
              name: "Arcade Lead",
              alg: 4, fb: 7, pan: :center,
              pms: 2, lfo_freq: 196, lfo_wave: 2, pmd: 18,
              operators: [
                { ar: 31, d1r: 8, d2r: 1, rr: 8, d1l: 2, tl: 14, ks: 1, mul: 1, dt1: 2, dt2: 0 },
                { ar: 31, d1r: 4, d2r: 1, rr: 7, d1l: 1, tl: 0,  ks: 0, mul: 1, dt1: 1, dt2: 0 },
                { ar: 31, d1r: 10, d2r: 2, rr: 8, d1l: 3, tl: 24, ks: 1, mul: 2, dt1: 6, dt2: 0 },
                { ar: 31, d1r: 5, d2r: 1, rr: 7, d1l: 1, tl: 4,  ks: 0, mul: 1, dt1: 5, dt2: 0 }
              ]
            ),
            bell: Patch.new(
              name: "OPM Tubular Bell",
              alg: 4, fb: 1, pan: :center,
              operators: [
                { ar: 31, d1r: 9, d2r: 5, rr: 5, d1l: 4, tl: 20, ks: 1, mul: 3, dt1: 1, dt2: 2 },
                { ar: 31, d1r: 7, d2r: 4, rr: 4, d1l: 3, tl: 2,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 11, d2r: 6, rr: 5, d1l: 6, tl: 26, ks: 1, mul: 5, dt1: 5, dt2: 1 },
                { ar: 31, d1r: 8, d2r: 4, rr: 4, d1l: 3, tl: 4,  ks: 1, mul: 2, dt1: 2, dt2: 0 }
              ]
            ),
            organ: Patch.new(
              name: "Jazz Organ",
              alg: 7, fb: 3, pan: :center,
              operators: [
                { ar: 31, d1r: 0, d2r: 0, rr: 10, d1l: 0, tl: 8,  ks: 0, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 0, d2r: 0, rr: 10, d1l: 0, tl: 12, ks: 0, mul: 2, dt1: 2, dt2: 0 },
                { ar: 31, d1r: 0, d2r: 0, rr: 10, d1l: 0, tl: 16, ks: 0, mul: 4, dt1: 6, dt2: 0 },
                { ar: 31, d1r: 0, d2r: 0, rr: 10, d1l: 0, tl: 22, ks: 0, mul: 8, dt1: 1, dt2: 0 }
              ]
            ),
            marimba: Patch.new(
              name: "Marimba",
              alg: 4, fb: 2, pan: :center,
              operators: [
                { ar: 31, d1r: 22, d2r: 12, rr: 10, d1l: 14, tl: 18, ks: 1, mul: 4, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 13, d2r: 8,  rr: 9,  d1l: 10, tl: 0,  ks: 1, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 24, d2r: 14, rr: 10, d1l: 15, tl: 28, ks: 1, mul: 6, dt1: 1, dt2: 0 },
                { ar: 31, d1r: 14, d2r: 9,  rr: 9,  d1l: 11, tl: 6,  ks: 1, mul: 1, dt1: 5, dt2: 0 }
              ]
            ),
            strings: Patch.new(
              name: "FM Strings",
              alg: 4, fb: 5, pan: :center,
              pms: 2, lfo_freq: 192, lfo_wave: 2, pmd: 12,
              operators: [
                { ar: 17, d1r: 4, d2r: 0, rr: 5, d1l: 1, tl: 22, ks: 0, mul: 1, dt1: 3, dt2: 0 },
                { ar: 16, d1r: 3, d2r: 0, rr: 5, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 3, dt2: 0 },
                { ar: 18, d1r: 4, d2r: 0, rr: 5, d1l: 1, tl: 24, ks: 0, mul: 1, dt1: 7, dt2: 0 },
                { ar: 17, d1r: 3, d2r: 0, rr: 5, d1l: 1, tl: 2,  ks: 0, mul: 1, dt1: 7, dt2: 0 }
              ]
            ),
            kick: Patch.new(
              name: "FM Kick",
              alg: 4, fb: 6, pan: :center,
              operators: [
                { ar: 31, d1r: 24, d2r: 18, rr: 12, d1l: 12, tl: 8,  ks: 0, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 17, d2r: 14, rr: 11, d1l: 10, tl: 0,  ks: 0, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 27, d2r: 20, rr: 13, d1l: 14, tl: 18, ks: 0, mul: 3, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 19, d2r: 15, rr: 12, d1l: 12, tl: 4,  ks: 0, mul: 1, dt1: 0, dt2: 0 }
              ]
            ),
            snare: Patch.new(
              name: "OPM Snare",
              alg: 6, fb: 5, pan: :center,
              noise_enable: true, noise_freq: 16,
              operators: [
                { ar: 31, d1r: 22, d2r: 14, rr: 11, d1l: 12, tl: 16, ks: 0, mul: 2, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 18, d2r: 14, rr: 11, d1l: 12, tl: 8,  ks: 0, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 20, d2r: 16, rr: 11, d1l: 15, tl: 127, ks: 0, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 16, d2r: 12, rr: 10, d1l: 9,  tl: 2,  ks: 0, mul: 1, dt1: 0, dt2: 0 }
              ]
            ),
            hihat: Patch.new(
              name: "OPM HiHat",
              alg: 7, fb: 0, pan: :center,
              noise_enable: true, noise_freq: 29,
              operators: [
                { ar: 31, d1r: 24, d2r: 18, rr: 13, d1l: 15, tl: 127, ks: 0, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 24, d2r: 18, rr: 13, d1l: 15, tl: 127, ks: 0, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 24, d2r: 18, rr: 13, d1l: 15, tl: 127, ks: 0, mul: 1, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 23, d2r: 18, rr: 13, d1l: 12, tl: 8,   ks: 0, mul: 1, dt1: 0, dt2: 0 }
              ]
            ),
            coin: Patch.new(
              name: "Arcade Coin",
              alg: 4, fb: 3, pan: :center,
              operators: [
                { ar: 31, d1r: 18, d2r: 10, rr: 8, d1l: 12, tl: 22, ks: 0, mul: 5, dt1: 1, dt2: 1 },
                { ar: 31, d1r: 12, d2r: 8,  rr: 8, d1l: 8,  tl: 0,  ks: 0, mul: 2, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 20, d2r: 12, rr: 8, d1l: 14, tl: 26, ks: 0, mul: 7, dt1: 5, dt2: 2 },
                { ar: 31, d1r: 13, d2r: 8,  rr: 8, d1l: 9,  tl: 4,  ks: 0, mul: 4, dt1: 2, dt2: 0 }
              ]
            ),
            laser: Patch.new(
              name: "FM Laser",
              alg: 0, fb: 7, pan: :center,
              operators: [
                { ar: 31, d1r: 16, d2r: 10, rr: 9, d1l: 8, tl: 14, ks: 0, mul: 3, dt1: 0, dt2: 3 },
                { ar: 31, d1r: 14, d2r: 10, rr: 9, d1l: 7, tl: 16, ks: 0, mul: 2, dt1: 2, dt2: 1 },
                { ar: 31, d1r: 15, d2r: 11, rr: 9, d1l: 8, tl: 12, ks: 0, mul: 1, dt1: 5, dt2: 0 },
                { ar: 31, d1r: 13, d2r: 10, rr: 9, d1l: 6, tl: 0,  ks: 0, mul: 1, dt1: 0, dt2: 0 }
              ]
            ),
            explosion: Patch.new(
              name: "OPM Explosion",
              alg: 6, fb: 7, pan: :center,
              noise_enable: true, noise_freq: 4,
              operators: [
                { ar: 31, d1r: 12, d2r: 8, rr: 6, d1l: 6, tl: 10, ks: 0, mul: 0, dt1: 0, dt2: 3 },
                { ar: 31, d1r: 10, d2r: 7, rr: 6, d1l: 5, tl: 6,  ks: 0, mul: 0, dt1: 0, dt2: 0 },
                { ar: 31, d1r: 14, d2r: 9, rr: 6, d1l: 8, tl: 18, ks: 0, mul: 1, dt1: 0, dt2: 2 },
                { ar: 31, d1r: 9,  d2r: 7, rr: 5, d1l: 4, tl: 0,  ks: 0, mul: 1, dt1: 0, dt2: 0 }
              ]
            )
          }
        end
      end
    end
  end
end
