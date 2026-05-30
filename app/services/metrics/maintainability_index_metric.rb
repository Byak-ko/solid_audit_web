module Metrics
  # Microsoft / SEI three-metric Maintainability Index, normalised to 0..100.
  # MI = max(0, (171 - 5.2 * ln(V) - 0.23 * G - 16.2 * ln(LOC)) * 100 / 171)
  #   V   = Halstead volume
  #   G   = average cyclomatic complexity per method
  #   LOC = lines of code (non-comment)
  module MaintainabilityIndexMetric
    HIGH_BAND   = 85
    MEDIUM_BAND = 65

    module_function

    def call(volume:, avg_cc:, loc:)
      v = [ volume.to_f, 1.0 ].max
      l = [ loc.to_i, 1 ].max
      g = avg_cc.to_f.positive? ? avg_cc.to_f : 1.0

      raw = 171.0 - 5.2 * Math.log(v) - 0.23 * g - 16.2 * Math.log(l)
      ((raw * 100.0 / 171.0)).clamp(0.0, 100.0).round(2)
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
