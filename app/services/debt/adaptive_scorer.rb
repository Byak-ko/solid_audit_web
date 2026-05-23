module Debt
  class AdaptiveScorer
    BASE_MINUTES = {
      "srp" => 60,
      "ocp" => 45,
      "lsp" => 30,
      "isp" => 20,
      "dip" => 30
    }.freeze

    def initialize(violation, file_metrics, project_stats: {})
      @violation = violation
      # Prefer the class-level metrics carried inside the violation hash; fall
      # back to the per-file aggregate only when absent (e.g. future analyzers).
      @metrics = violation[:metrics] || file_metrics
      @project_stats = project_stats
    end

    def call
      score = base_score
      sev = severity(score)
      multiplier = severity_multiplier(sev)

      cost = BASE_MINUTES[@violation[:principle]] *
        multiplier *
        coupling_factor *
        size_factor *
        frequency_multiplier *
        complexity_factor

      {
        base_score: score,
        severity: sev,
        remediation_minutes: cost.round
      }
    end

    private

    def base_score
      case @violation[:principle]
      when "srp" then srp_score
      when "ocp" then ocp_score
      when "lsp" then 70
      when "isp" then isp_score
      when "dip" then dip_score
      else 50
      end
    end

    def srp_score
      # Each factor contributes at most 40 / 40 / 20 = 100 total.
      # LCOM4 uses log₂ so the score doesn't explode for very disconnected classes.
      wmc_part  = [ (@metrics[:wmc].to_f / 20) * 40, 40 ].min
      lcom_part = [ Math.log2([ @metrics[:lcom4], 1 ].max) * 20, 40 ].min
      loc_part  = [ (@metrics[:loc].to_f / 300) * 20, 20 ].min
      [ 100, wmc_part + lcom_part + loc_part ].min
    end

    def ocp_score
      branches = @violation[:ocp_branches] || 0
      type_checks = @violation.fetch(:type_check_count, 0)
      [ 100, (branches.to_f / 5) * 60 + type_checks * 10 ].min
    end

    def isp_score
      methods = @metrics[:wmc] || 0
      usage_ratio = @violation.fetch(:usage_ratio, 1.0)
      [ 100, (methods.to_f / 10) * 50 + (1 - usage_ratio) * 50 ].min
    end

    def dip_score
      instantiations = @violation[:direct_instantiations] || 0
      [ 100, instantiations * 20 ].min
    end

    def severity(score)
      if score > 75
        "critical"
      elsif score > 50
        "high"
      elsif score > 25
        "medium"
      else
        "low"
      end
    end

    def severity_multiplier(sev)
      case sev
      when "critical" then 2.0
      when "high"     then 1.5
      when "medium"   then 1.0
      when "low"      then 0.5
      end
    end

    def coupling_factor
      1 + (@metrics[:cbo].to_f / 10) * 0.5
    end

    def size_factor
      1 + Math.log10([ @metrics[:loc], 1 ].max)
    end

    def frequency_multiplier
      count = @project_stats.dig(:violation_counts, @violation[:principle]) || 0
      count > 10 ? 1.3 : 1.0
    end

    def complexity_factor
      avg_cc = @metrics[:avg_cc] || 1.0
      1 + (avg_cc / 5.0) * 0.4
    end
  end
end
