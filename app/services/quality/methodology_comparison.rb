module Quality
  # Computes the project-wide normalised scores for each methodology and
  # sets the per-file flagged_by_* booleans + consensus_count.
  #
  # All output is written to typed columns (no JSONB):
  #   - analyses.ck_score (integer 0..100)
  #   - analyses.maintainability_index (integer 0..100)
  #   - analyses.halstead_health (integer 0..100)
  #   - analyses.halstead_bugs (float)
  #   - analyses.mood_mhf / mood_mif / mood_cof (float 0..1)
  #   - file_reports.flagged_by_sqale / ck / mi / halstead (boolean)
  #   - file_reports.consensus_count (integer 0..4)
  class MethodologyComparison
    MI_BAND_LOW = 65
    HALSTEAD_BUGS_FLAG = 1.0
    SQALE_TOP_QUARTILE = 0.75 # cumulative percentile threshold

    def initialize(analysis, mood:)
      @analysis = analysis
      @mood = mood
    end

    def call
      ActiveRecord::Base.transaction do
        update_project_scores
        update_file_flags
      end
      @analysis.reload
    end

    private

    def update_project_scores
      reports = @analysis.file_reports.to_a

      ck_score        = CkThresholds.project_score(reports)
      mi_avg          = average_mi(reports)
      total_bugs      = reports.sum { |r| r.halstead_bugs.to_f }
      halstead_health = compute_halstead_health(total_bugs, reports)

      @analysis.update!(
        ck_score: ck_score,
        maintainability_index: mi_avg,
        halstead_health: halstead_health,
        halstead_bugs: total_bugs.round(3),
        mood_mhf: @mood&.mhf,
        mood_mif: @mood&.mif,
        mood_cof: @mood&.cof
      )
    end

    def update_file_flags
      reports = @analysis.file_reports.to_a
      sqale_threshold = sqale_threshold_for(reports)

      reports.each do |r|
        flagged_sqale    = r.debt_score.to_f >= sqale_threshold && sqale_threshold.positive?
        flagged_ck       = CkThresholds.file_worst_status(r) == :critical
        flagged_mi       = r.mi.to_f.positive? && r.mi.to_f < MI_BAND_LOW
        flagged_halstead = r.halstead_bugs.to_f > HALSTEAD_BUGS_FLAG

        count = [ flagged_sqale, flagged_ck, flagged_mi, flagged_halstead ].count(true)

        r.update_columns(
          flagged_by_sqale:    flagged_sqale,
          flagged_by_ck:       flagged_ck,
          flagged_by_mi:       flagged_mi,
          flagged_by_halstead: flagged_halstead,
          consensus_count:     count
        )
      end
    end

    def average_mi(reports)
      values = reports.map { |r| r.mi.to_f }.reject(&:zero?)
      return 100 if values.empty?
      (values.sum / values.size).round
    end

    # Industry-calibrated normalisation: Halstead estimates ~0.3-0.5 bugs/kLOC
    # for clean code and 5+ for risky code. Each bug per kLOC subtracts 7
    # points, so a typical project (1 bug/kLOC) lands around 93 and a
    # 15+ bugs/kLOC project hits 0.
    def compute_halstead_health(total_bugs, reports)
      total_loc = reports.sum { |r| r.loc.to_i }
      return 100 if total_loc.zero?
      bug_density_per_kloc = total_bugs / [ total_loc / 1000.0, 0.001 ].max
      penalty = (bug_density_per_kloc * 7.0).clamp(0, 100)
      (100.0 - penalty).round
    end

    # Top quartile threshold of file_reports.debt_score; files at or above
    # this score are considered SQALE-flagged.
    def sqale_threshold_for(reports)
      scores = reports.map { |r| r.debt_score.to_f }.reject(&:zero?)
      return 0.0 if scores.empty?

      sorted = scores.sort
      idx = (sorted.size * SQALE_TOP_QUARTILE).floor
      sorted[idx] || sorted.last
    end
  end
end
