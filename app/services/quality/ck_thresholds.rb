module Quality
  # Empirically validated bands from Chidamber & Kemerer / NASA / SEI literature.
  # Each band returns :good / :warning / :critical for a given metric value.
  module CkThresholds
    THRESHOLDS = {
      wmc:   { warning: 10, critical: 20 },
      cbo:   { warning: 5,  critical: 10 },
      lcom4: { warning: 2,  critical: 3  },
      dit:   { warning: 3,  critical: 5  },
      rfc:   { warning: 20, critical: 50 }
    }.freeze

    STATUS_SCORE = { good: 100, warning: 60, critical: 20 }.freeze

    METRIC_LABELS = {
      wmc:   "Weighted Methods per Class",
      cbo:   "Coupling Between Objects",
      lcom4: "Lack of Cohesion (LCOM4)",
      dit:   "Depth of Inheritance Tree",
      rfc:   "Response For a Class"
    }.freeze

    module_function

    def status_for(metric, value)
      bands = THRESHOLDS[metric.to_sym] or return :good
      v = value.to_f
      return :critical if v >= bands[:critical]
      return :warning  if v >= bands[:warning]
      :good
    end

    def metric_score(metric, value)
      STATUS_SCORE[status_for(metric, value)] || 0
    end

    def project_score(file_reports)
      return 100 if file_reports.empty?

      worst_per_metric = THRESHOLDS.keys.map do |m|
        worst = file_reports.map { |r| status_for(m, r.public_send(m)) }
        worst_status = if worst.include?(:critical)
                         :critical
                       elsif worst.include?(:warning)
                         :warning
                       else
                         :good
                       end
        STATUS_SCORE[worst_status]
      end

      (worst_per_metric.sum.to_f / worst_per_metric.size).round
    end

    def file_worst_status(file_report)
      worst = THRESHOLDS.keys.map { |m| status_for(m, file_report.public_send(m)) }
      return :critical if worst.include?(:critical)
      return :warning  if worst.include?(:warning)
      :good
    end
  end
end
