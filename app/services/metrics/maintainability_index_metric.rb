module Metrics
  # Microsoft / SEI three-metric Maintainability Index, normalised to 0..100.
  # MI = max(0, (171 - 5.2 * ln(V) - 0.23 * G - 16.2 * ln(LOC)) * 100 / 171)
  #   V   = Halstead volume
  #   G   = average cyclomatic complexity per method
  #   LOC = lines of code (non-comment)
  module MaintainabilityIndexMetric
    # The SEI bands (85 / 65) are defined on the raw 171-point scale; applied to
    # the normalised value they must be rescaled by 100/171.
    RAW_SCALE   = 171.0
    HIGH_BAND   = (85 * 100 / RAW_SCALE).round(1)
    MEDIUM_BAND = (65 * 100 / RAW_SCALE).round(1)

    module_function

    def call(volume:, avg_cc:, loc:)
      v = [ volume.to_f, 1.0 ].max
      l = [ loc.to_i, 1 ].max
      g = avg_cc.to_f.positive? ? avg_cc.to_f : 1.0

      raw = RAW_SCALE - 5.2 * Math.log(v) - 0.23 * g - 16.2 * Math.log(l)
      (raw * 100.0 / RAW_SCALE).clamp(0.0, 100.0).round(2)
    end

    def band(mi)
      mi = mi.to_f
      if mi >= HIGH_BAND
        :high
      elsif mi >= MEDIUM_BAND
        :medium
      else
        :low
      end
    end
  end
end
