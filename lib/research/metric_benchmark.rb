module Research
  class MetricBenchmark
    CK_METRICS = Quality::CkThresholds::THRESHOLDS.keys.freeze
    FILE_METRICS = %w[loc wmc cbo lcom4 dit rfc mi halstead_bugs debt_minutes].freeze
    WARNING_SHARE = 0.20
    CRITICAL_SHARE = 0.10
    PERCENTILES = [ 0.5, 0.75, 0.9 ].freeze
    MIN_FILES_PER_PROJECT = 30
    SIZE_GROUPS = [
      { key: "small",  label: "до 5 тис. рядків",   range: 0...5_000 },
      { key: "medium", label: "5–20 тис. рядків",   range: 5_000...20_000 },
      { key: "large",  label: "понад 20 тис. рядків", range: 20_000..Float::INFINITY }
    ].freeze

    def self.percentile_key(q)
      :"p#{(q * 100).round}"
    end

    def self.calibrated_thresholds(projects)
      new(projects).calibrated_thresholds
    end

    def initialize(projects)
      @projects = projects
      @files = projects.flat_map do |p|
        weight = 1.0 / (p["file_reports"].size.nonzero? || 1) / projects.size
        p["file_reports"].map { |f| [ f, weight, p ] }
      end
    end

    def call
      {
        target_shares: { warning: WARNING_SHARE, critical: CRITICAL_SHARE },
        thresholds: thresholds_table,
        size_groups: size_groups,
        correlations: correlations,
        files: @files.size
      }
    end

    def calibrated_thresholds
      @calibrated_thresholds ||= CK_METRICS.to_h do |m|
        values = @files.map { |f, w, _| [ f[m.to_s].to_f, w ] }
        warning = smallest_threshold(values, WARNING_SHARE)
        critical = [ smallest_threshold(values, CRITICAL_SHARE), warning + 1 ].max
        [ m, { warning: warning, critical: critical } ]
      end
    end

    def self.status_score(value, bands)
      v = value.to_f
      return Quality::CkThresholds::STATUS_SCORE[:critical] if v >= bands[:critical]
      return Quality::CkThresholds::STATUS_SCORE[:warning] if v >= bands[:warning]
      Quality::CkThresholds::STATUS_SCORE[:good]
    end

    private

    def thresholds_table
      CK_METRICS.map do |m|
        values = @files.map { |f, w, _| [ f[m.to_s].to_f, w ] }
        system = Quality::CkThresholds::THRESHOLDS[m]
        calibrated = calibrated_thresholds[m]
        {
          metric: m.to_s,
          percentiles: PERCENTILES.to_h { |q| [ self.class.percentile_key(q), weighted_percentile(values, q) ] },
          system: system,
          calibrated: calibrated,
          system_shares: shares(values, system),
          calibrated_shares: shares(values, calibrated),
          p90_by_size: SIZE_GROUPS.to_h do |g|
            group = @files.select { |_, _, p| g[:range].cover?(p["loc"].to_i) }.map { |f, w, _| [ f[m.to_s].to_f, w ] }
            [ g[:key].to_sym, group.empty? ? nil : weighted_percentile(group, 0.9) ]
          end
        }
      end
    end

    def size_groups
      SIZE_GROUPS.map do |g|
        members = @projects.select { |p| g[:range].cover?(p["loc"].to_i) }
        { key: g[:key], label: g[:label], projects: members.map { |p| p["name"] }, files: members.sum { |p| p["file_reports"].size } }
      end
    end

    def shares(values, bands)
      total = values.sum { |_, w| w }
      {
        warning: values.sum { |v, w| v >= bands[:warning] ? w : 0 } / total,
        critical: values.sum { |v, w| v >= bands[:critical] ? w : 0 } / total
      }
    end

    def smallest_threshold(values, target)
      total = values.sum { |_, w| w }
      candidates = values.map(&:first).flat_map { |v| [ v.floor, v.floor + 1 ] }.uniq.select { |t| t >= 1 }.sort
      candidates.find { |t| values.sum { |v, w| v >= t ? w : 0 } / total <= target } || (values.map(&:first).max.floor + 1)
    end

    def weighted_percentile(values, q)
      sorted = values.sort_by(&:first)
      total = sorted.sum(&:last)
      acc = 0.0
      sorted.each do |v, w|
        acc += w
        return v if acc / total >= q - 1e-12
      end
      sorted.last&.first
    end

    def correlations
      columns = FILE_METRICS.map { |m| @files.map { |f, _, _| f[m].to_f } }
      pooled = columns.map { |a| columns.map { |b| Stats.spearman(a, b) } }
      loc = FILE_METRICS.index("loc")
      partial = FILE_METRICS.each_index.map do |i|
        FILE_METRICS.each_index.map do |j|
          next 1.0 if i == j
          next nil if i == loc || j == loc
          partial_correlation(pooled[i][j], pooled[i][loc], pooled[j][loc])
        end
      end

      eligible = @projects.select { |p| p["file_reports"].size >= MIN_FILES_PER_PROJECT }
      per_project = eligible.map do |p|
        cols = FILE_METRICS.map { |m| p["file_reports"].map { |f| f[m].to_f } }
        cols.map { |a| cols.map { |b| Stats.spearman(a, b) } }
      end
      median = FILE_METRICS.each_index.map do |i|
        FILE_METRICS.each_index.map do |j|
          values = per_project.map { |mat| mat[i][j] }.reject { |v| v.nil? || v.nan? }
          values.empty? ? nil : Stats.percentile(values, 0.5)
        end
      end

      { labels: FILE_METRICS, pooled: pooled, partial_loc: partial, median_per_project: median, projects_in_median: eligible.size }
    end

    def partial_correlation(rxy, rxz, ryz)
      denominator = Math.sqrt((1 - rxz**2) * (1 - ryz**2))
      denominator.zero? ? nil : (rxy - rxz * ryz) / denominator
    end
  end
end
