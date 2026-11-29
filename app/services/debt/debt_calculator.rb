module Debt
  class DebtCalculator
    RATING_THRESHOLDS = {
      "A" => 5,
      "B" => 10,
      "C" => 20,
      "D" => 50
    }.freeze

    # SonarQube / SQALE industry standard: 0.06 working days per line of code.
    # 0.06 days × 8 hours/day × 60 min/hour = 28.8 min/LOC.
    # Using plain 0.06 * 60 = 3.6 min/LOC (treating days as hours) inflates TDR
    # by 8× for small projects, producing unrealistic E ratings for clean libraries.
    DEVELOPMENT_COST_PER_LOC_MINUTES = 0.06 * 8 * 60

    def initialize(file_results)
      @file_results = file_results
    end

    def call
      total_loc = @file_results.sum { |f| f[:metrics][:loc] }
      total_debt = @file_results.sum { |f| f[:debt_minutes] }

      development_cost = total_loc * DEVELOPMENT_COST_PER_LOC_MINUTES
      tdr = development_cost > 0 ? (total_debt.to_f / development_cost) * 100 : 0
      # Rate the rounded value that is stored and shown; the float cost constant
      # (28.799999…) would otherwise push an exact 5.00 % into band B.
      rating = self.class.rating_for(tdr)

      Rails.logger.info "[DebtCalculator] Total LOC=#{total_loc}, Total debt=#{total_debt}min (#{(total_debt / 60.0).round(1)}h), TDR=#{tdr.round(2)}%, Rating=#{rating}"

      {
        total_debt_minutes: total_debt,
        tdr_percent: tdr.round(2),
        rating: rating,
        total_files: @file_results.size,
        total_violations: @file_results.sum { |f| f[:violations].size }
      }
    end

    def self.rating_for(tdr_percent)
      rounded = tdr_percent.to_f.round(2)
      RATING_THRESHOLDS.each { |rating, threshold| return rating if rounded <= threshold }
      "E"
    end

    def self.score_violations(violations, metrics, project_stats: {})
      violations.map do |violation|
        result = AdaptiveScorer.new(violation, metrics, project_stats: project_stats).call
        violation.merge(
          severity: result[:severity],
          remediation_minutes: result[:remediation_minutes],
          base_score: result[:base_score]
        )
      end
    end
  end
end
