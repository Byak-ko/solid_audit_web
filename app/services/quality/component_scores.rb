module Quality
  # The normalisation rules that turn each methodology's raw output into a
  # 0..100 score (higher = better). The analysis pipeline and the research
  # experiments both call these, so a recomputed baseline matches production.
  module ComponentScores
    SECURITY_PENALTIES = { critical: 10, high: 5, medium: 2 }.freeze
    SECURITY_FLOOR = 10
    HALSTEAD_PENALTY_PER_BUG_PER_KLOC = 7.0

    module_function

    def sqale(tdr_percent)
      [ 100 - tdr_percent.to_f, 0 ].max.round
    end

    def ck(file_reports)
      CkThresholds.project_score(file_reports)
    end

    # Files whose MI is exactly 0 carry no signal (no parsable code) and are skipped.
    def mi(mi_values)
      values = mi_values.map(&:to_f).reject(&:zero?)
      return 100 if values.empty?
      (values.sum / values.size).round
    end

    # Halstead estimates ~0.3–0.5 delivered bugs per kLOC for clean code; each
    # bug per kLOC costs 7 points, so ~15 bugs/kLOC reaches 0.
    def halstead(total_bugs, total_loc)
      return 100 if total_loc.to_i.zero?
      density = total_bugs.to_f / [ total_loc / 1000.0, 0.001 ].max
      (100.0 - (density * HALSTEAD_PENALTY_PER_BUG_PER_KLOC).clamp(0, 100)).round
    end

    # -10 per critical, -5 per high, -2 per medium finding, floored at 10 so a
    # handful of findings cannot zero out a whole project.
    def security(severity_counts)
      penalty = SECURITY_PENALTIES.sum { |sev, points| points * severity_counts.fetch(sev, 0).to_i }
      (100 - penalty).clamp(SECURITY_FLOOR, 100)
    end

    def security_rating(score)
      if score >= 90 then "S:A"
      elsif score >= 75 then "S:B"
      elsif score >= 60 then "S:C"
      elsif score >= 40 then "S:D"
      else "S:E"
      end
    end
  end
end
