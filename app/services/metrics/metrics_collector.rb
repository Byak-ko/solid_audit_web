module Metrics
  class MetricsCollector
    def initialize(parsed_class, class_map:)
      @parsed_class = parsed_class
      @class_map = class_map
    end

    def call
      wmc_stats = WmcMetric.new(@parsed_class).stats

      {
        loc: LocMetric.new(@parsed_class).call,
        wmc: wmc_stats[:wmc],
        cbo: CboMetric.new(@parsed_class).call,
        lcom4: Lcom4Metric.new(@parsed_class).call,
        dit: DitMetric.new(@parsed_class, class_map: @class_map).call,
        rfc: RfcMetric.new(@parsed_class).call,
        avg_cc: wmc_stats[:avg_cc]
      }
    end
  end
end
