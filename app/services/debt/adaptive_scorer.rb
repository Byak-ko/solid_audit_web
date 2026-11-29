module Debt
  class AdaptiveScorer
    BASE_MINUTES = {
      "srp" => 60,
      "ocp" => 45,
      "lsp" => 30,
      "isp" => 20,
      "dip" => 30
    }.freeze

    # Each contextual factor adds a small bonus (0..0.5) that is then averaged.
    # The average is added to 1, so the final contextual multiplier sits between
    # 1.0 (no contextual bonus) and 1.5 (everything maxed out). Combined with
    # severity (max ×2.0) this caps a critical SRP fix at ≈3 hours and a high
    # SRP fix at ≈2.25 hours, regardless of project size — matching empirical
    # remediation studies. The previous purely multiplicative chain inflated
    # those fixes to 8+ hours for large repositories.
    BONUS_CEILING = 0.5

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
      sev_multiplier = severity_multiplier(sev)

      bonuses = [ coupling_bonus, size_bonus, complexity_bonus, frequency_bonus ]
      context_multiplier = 1.0 + (bonuses.sum / bonuses.size.to_f)

      cost = BASE_MINUTES[@violation[:principle]] * sev_multiplier * context_multiplier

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
      methods = @violation[:module_methods] || 0
      usage_ratio = @violation[:usage_ratio] || 1.0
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

    # Each *_bonus returns a value in [0, BONUS_CEILING].
    # CBO = 10 saturates the bonus.
    def coupling_bonus
      (@metrics[:cbo].to_f / 20.0).clamp(0.0, BONUS_CEILING)
    end

    # Saturates around LOC = 10_000 (log10 = 4 → 4/8 = 0.5).
    def size_bonus
      (Math.log10([ @metrics[:loc], 1 ].max) / 8.0).clamp(0.0, BONUS_CEILING)
    end

    # avg_cc = 5 saturates the bonus.
    def complexity_bonus
      ((@metrics[:avg_cc].to_f - 1.0) / 8.0).clamp(0.0, BONUS_CEILING)
    end

    # Discrete: 0.3 if the same principle is violated more than 10 times, else 0.
    def frequency_bonus
      count = @project_stats.dig(:violation_counts, @violation[:principle]) || 0
      count > 10 ? 0.3 : 0.0
    end
  end
end
