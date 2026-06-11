module Quality
  # Unified Quality Index (UQI) — a single 0..100 composite that aggregates the
  # four established quality methodologies plus the security score onto ONE
  # common scale.
  #
  # The motivation: SQALE (a debt *ratio*), C&K (coupling/cohesion *bands*),
  # the Maintainability Index (a 171-point *formula*) and Halstead (a predicted
  # *bug density*) each answer "is this code healthy?" in incompatible units, so
  # their raw values cannot be compared or averaged directly. MethodologyComparison
  # already normalises each to 0..100 (higher = better); UQI takes the final step
  # and combines them with documented weights into one figure that can be ranked,
  # compared between projects, and tracked across re-analyses of the same repo.
  #
  # Weights (sum = 1.0) and their rationale:
  #   - SQALE 0.30    — remediation effort vs. development cost is the primary,
  #                     industry-dominant maintainability signal (SonarQube/SQALE).
  #   - C&K   0.25    — structural OO design quality (coupling, cohesion,
  #                     complexity); empirically linked to fault-proneness.
  #   - MI    0.20    — SEI composite maintainability (volume + complexity + size).
  #   - Sec.  0.15    — security is a first-class ISO/IEC 25010 quality attribute.
  #   - Hals. 0.10    — predicted defect density; weighted lowest because the MI
  #                     formula already consumes Halstead volume, so the two
  #                     partially overlap and double-counting is undesirable.
  class UnifiedQualityScore
    WEIGHTS = {
      sqale:    0.30,
      ck:       0.25,
      mi:       0.20,
      security: 0.15,
      halstead: 0.10
    }.freeze

    COMPONENT_LABELS = {
      sqale:    "SQALE (technical debt)",
      ck:       "C&K structural metrics",
      mi:       "Maintainability Index",
      security: "Security",
      halstead: "Halstead complexity"
    }.freeze

    GRADE_BANDS = [
      [ 85, "A" ], [ 70, "B" ], [ 55, "C" ], [ 40, "D" ]
    ].freeze

    def initialize(analysis)
      @analysis = analysis
    end

    def call
      score = self.class.compute(@analysis)
      @analysis.update!(unified_quality_score: score)
      score
    end

    # Weighted 0..100 composite for the analysis.
    def self.compute(analysis)
      scores = component_scores(analysis)
      weighted = WEIGHTS.sum { |key, weight| scores[key] * weight }
      weighted.round.clamp(0, 100)
    end

    # Raw per-methodology scores (already normalised to 0..100, higher = better).
    def self.component_scores(analysis)
      {
        sqale:    [ 100 - analysis.tdr_percent.to_f, 0 ].max.round,
        ck:       analysis.ck_score.to_i,
        mi:       analysis.maintainability_index.to_i,
        security: analysis.security_score.to_i,
        halstead: analysis.halstead_health.to_i
      }
    end

    # Per-methodology contribution to the final score, for charts/tables:
    # [{ key:, label:, weight:, raw:, contribution: }, ...] in WEIGHTS order.
    def self.breakdown(analysis)
      scores = component_scores(analysis)
      WEIGHTS.map do |key, weight|
        raw = scores[key]
        {
          key: key,
          label: COMPONENT_LABELS[key],
          weight: weight,
          raw: raw,
          contribution: (raw * weight).round(1)
        }
      end
    end

    def self.grade_for(score)
      return nil if score.nil?
      GRADE_BANDS.each { |threshold, letter| return letter if score >= threshold }
      "E"
    end
  end
end
