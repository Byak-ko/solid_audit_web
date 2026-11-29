module Research
  # Experiment: how sensitive is the Unified Quality Index (IQ) to the choices
  # built into it — the component weights, the way C&K is aggregated over
  # files, and how each component is normalised?
  #
  # Input is a frozen dataset (see Research::Collector); nothing here touches
  # the database, so the analysis is fully reproducible from dataset.json.
  class IqSensitivity
    COMPONENTS = %i[sqale ck mi security halstead].freeze

    COMPONENT_LABELS = {
      sqale:    "SQALE (техборг)",
      ck:       "C&K (метрики класів)",
      mi:       "Індекс підтримуваності",
      security: "Безпека",
      halstead: "Халстед"
    }.freeze

    DELTAS = [ -0.5, -0.25, -0.1, 0.1, 0.25, 0.5 ].freeze

    CONFIGURATIONS = {
      "B0" => { label: "Базовий (як у системі)",        ck: :worst, security: :absolute, normalization: :absolute },
      "V1" => { label: "C&K: середнє по файлах",         ck: :share, security: :absolute, normalization: :absolute },
      "V2" => { label: "C&K: 90-й перцентиль",           ck: :p90,   security: :absolute, normalization: :absolute },
      "V3" => { label: "Безпека: з поправкою на розмір", ck: :worst, security: :density,  normalization: :absolute },
      "V4" => { label: "Мін–макс нормування",            ck: :worst, security: :absolute, normalization: :minmax },
      "V5" => { label: "V1 + V3",                        ck: :share, security: :density,  normalization: :absolute },
      "V6" => { label: "C&K: пороги вибірки",            ck: :calibrated, security: :absolute, normalization: :absolute },
      "V7" => { label: "V6 + V3",                        ck: :calibrated, security: :density,  normalization: :absolute }
    }.freeze

    CK_METRICS = Quality::CkThresholds::THRESHOLDS.keys.freeze
    FileRow = Struct.new(:wmc, :cbo, :lcom4, :dit, :rfc, keyword_init: true)

    def initialize(dataset, seed: 20260930, samples: 10_000, kappa: 50, bootstrap: 2_000)
      @dataset = dataset
      @projects = dataset.fetch("projects").sort_by { |p| p["name"] }
      raise ArgumentError, "Need at least 3 projects, got #{@projects.size}" if @projects.size < 3

      @weights = COMPONENTS.map { |c| dataset.fetch("weights").fetch(c.to_s).to_f }
      @seed = seed
      @samples = samples
      @kappa = (kappa % 1).zero? ? kappa.to_i : kappa
      @bootstrap = bootstrap
      @reference_kloc = Stats.percentile(@projects.map { |p| p["loc"].to_f / 1000 }, 0.5)
      @benchmark = MetricBenchmark.new(@projects)
    end

    def call
      matrices = CONFIGURATIONS.to_h { |key, config| [ key, component_matrix(config) ] }
      base = matrices.fetch("B0")
      base_iq = iq_values(base, @weights)
      local_weights = draw_weights(@weights.map { |w| w * @kappa }, @seed)
      uniform_weights = draw_weights(Array.new(COMPONENTS.size, 1.0), @seed + 1)

      {
        meta: meta,
        weights: COMPONENTS.zip(@weights).to_h,
        baseline: baseline_table(base, base_iq),
        reproduction: reproduction(base, base_iq),
        descriptive: descriptive(base, base_iq),
        correlations: correlations(base, base_iq),
        contributions: contributions(base),
        oat: one_at_a_time(base, base_iq),
        montecarlo: {
          local: monte_carlo(base, base_iq, local_weights),
          uniform: monte_carlo(base, base_iq, uniform_weights)
        },
        variants: variants(matrices, base_iq, uniform_weights),
        benchmark: @benchmark.call
      }
    end

    private

    def meta
      {
        experiment: "iq_sensitivity",
        dataset_created_at: @dataset["created_at"],
        analyzer_version: @dataset["analyzer_version"],
        projects: @projects.size,
        seed: @seed,
        samples: @samples,
        kappa: @kappa,
        bootstrap: @bootstrap,
        reference_kloc: @reference_kloc.round(2)
      }
    end

    # ── Component scores ──────────────────────────────────────────────────

    def component_matrix(config)
      rows = @projects.map { |p| COMPONENTS.map { |c| component_score(p, c, config) } }
      config[:normalization] == :minmax ? min_max(rows) : rows
    end

    def component_score(project, component, config)
      files = project["file_reports"]
      case component
      when :sqale    then Quality::ComponentScores.sqale(project["tdr_percent"])
      when :ck       then ck_score(files, config[:ck])
      when :mi       then Quality::ComponentScores.mi(files.map { |f| f["mi"] })
      when :halstead then Quality::ComponentScores.halstead(files.sum { |f| f["halstead_bugs"].to_f }, project["loc"])
      when :security then security_score(project, config[:security])
      end.to_f
    end

    def ck_score(files, mode)
      rows = files.map { |f| FileRow.new(**CK_METRICS.to_h { |m| [ m, f[m.to_s] ] }) }
      return Quality::ComponentScores.ck(rows) if mode == :worst
      return 100 if rows.empty?
      return calibrated_ck_score(rows) if mode == :calibrated

      per_metric = CK_METRICS.map do |m|
        values = rows.map { |r| r[m].to_f }
        if mode == :share
          Stats.mean(values.map { |v| Quality::CkThresholds.metric_score(m, v) })
        else
          Quality::CkThresholds.metric_score(m, Stats.percentile(values, 0.9))
        end
      end
      Stats.mean(per_metric).round
    end

    def calibrated_ck_score(rows)
      bands = @benchmark.calibrated_thresholds
      Stats.mean(CK_METRICS.map { |m| Stats.mean(rows.map { |r| MetricBenchmark.status_score(r[m], bands[m]) }) }).round
    end

    # Same per-finding penalties, but scaled to the median project size of the
    # sample, so large codebases are not punished just for being large.
    def security_score(project, mode)
      counts = project["security_counts"].transform_keys(&:to_sym)
      return Quality::ComponentScores.security(counts) if mode == :absolute

      kloc = project["loc"].to_f / 1000
      return 100 if kloc.zero?
      penalty = Quality::ComponentScores::SECURITY_PENALTIES.sum { |sev, points| points * counts.fetch(sev, 0) }
      (100 - penalty * @reference_kloc / kloc).clamp(0, 100).round
    end

    # Relative normalisation: each component is stretched to 0..100 across the
    # sample; a component with no spread carries no ranking information (50).
    def min_max(rows)
      columns = rows.transpose.map do |col|
        lo, hi = col.minmax
        hi == lo ? col.map { 50.0 } : col.map { |v| 100.0 * (v - lo) / (hi - lo) }
      end
      columns.transpose
    end

    def iq_values(matrix, weights)
      matrix.map { |row| row.zip(weights).sum { |s, w| s * w } }
    end

    def grade(iq)
      Quality::UnifiedQualityScore.grade_for(iq.round.clamp(0, 100))
    end

    # ── Tables ────────────────────────────────────────────────────────────

    def baseline_table(matrix, iq)
      ranks = Stats.ordinal_ranks_desc(iq)
      @projects.each_with_index.map do |p, i|
        {
          name: p["name"], kind: p["kind"], files: p["files"], loc: p["loc"],
          scores: COMPONENTS.zip(matrix[i]).to_h, iq: iq[i], iq_int: iq[i].round.clamp(0, 100),
          grade: grade(iq[i]), rank: ranks[i]
        }
      end
    end

    def reproduction(matrix, iq)
      @projects.each_with_index.flat_map do |p, i|
        rows = COMPONENTS.each_with_index.map do |c, j|
          stored = p["scores"][c.to_s].to_f
          { name: p["name"], component: c.to_s, stored: stored, recomputed: matrix[i][j], diff: (matrix[i][j] - stored).abs }
        end
        stored_iq = p["uqi"].to_f
        recomputed = iq[i].round.clamp(0, 100)
        rows << { name: p["name"], component: "iq", stored: stored_iq, recomputed: recomputed, diff: (recomputed - stored_iq).abs }
      end
    end

    def descriptive(matrix, iq)
      columns = matrix.transpose
      rows = COMPONENTS.each_with_index.map do |c, j|
        describe(c.to_s, columns[j]).merge(weight: @weights[j])
      end
      rows << describe("iq", iq).merge(weight: 1.0)
    end

    def describe(name, values)
      {
        component: name, mean: Stats.mean(values), sd: Stats.sd(values),
        min: values.min, max: values.max, range: values.max - values.min,
        distinct: values.map { |v| v.round(2) }.uniq.size
      }
    end

    def correlations(matrix, iq)
      columns = matrix.transpose + [ iq ]
      labels = COMPONENTS.map(&:to_s) + [ "iq" ]
      { labels: labels, matrix: columns.map { |a| columns.map { |b| Stats.spearman(a, b) } } }
    end

    # Variance decomposition of IQ = Σ wᵢ·Sᵢ across projects:
    # Var(IQ) = Σ wᵢ·Cov(Sᵢ, IQ), so share_i = wᵢ·Cov(Sᵢ, IQ) / Var(IQ) sums to 1.
    def effective_shares(matrix, weights)
      iq = iq_values(matrix, weights)
      var = Stats.variance(iq)
      return nil if var.zero?
      matrix.transpose.each_with_index.map { |col, j| weights[j] * Stats.covariance(col, iq) / var }
    end

    def contributions(matrix)
      shares = effective_shares(matrix, @weights)
      rng = Random.new(@seed + 2)
      n = matrix.size
      boot = Array.new(COMPONENTS.size) { [] }
      @bootstrap.times do
        sample = Array.new(n) { matrix[rng.rand(n)] }
        s = effective_shares(sample, @weights) or next
        s.each_with_index { |v, j| boot[j] << v }
      end

      sds = matrix.transpose.map { |col| Stats.sd(col) }
      spread = sds.zip(@weights).sum { |sd, w| sd * w }
      COMPONENTS.each_with_index.map do |c, j|
        {
          component: c.to_s, nominal: @weights[j], effective: shares&.at(j),
          ci_low: boot[j].any? ? Stats.percentile(boot[j], 0.025) : nil,
          ci_high: boot[j].any? ? Stats.percentile(boot[j], 0.975) : nil,
          sd: sds[j], weighted_sd_share: spread.zero? ? nil : @weights[j] * sds[j] / spread
        }
      end
    end

    # Raise or lower one weight by δ (relative); the others shrink or grow in
    # proportion so the weights still sum to 1.
    def perturb(weights, index, delta)
      target = weights[index] * (1 + delta)
      scale = (1 - target) / (1 - weights[index])
      weights.each_with_index.map { |w, j| j == index ? target : w * scale }
    end

    def one_at_a_time(matrix, base_iq)
      base_ranks = Stats.ordinal_ranks_desc(base_iq)
      COMPONENTS.each_with_index.flat_map do |c, j|
        DELTAS.map do |delta|
          weights = perturb(@weights, j, delta)
          iq = iq_values(matrix, weights)
          ranks = Stats.ordinal_ranks_desc(iq)
          shifts = ranks.zip(base_ranks).map { |a, b| (a - b).abs }
          {
            component: c.to_s, delta: delta, weight: weights[j],
            tau: Stats.kendall_tau_b(base_iq, iq),
            projects_moved: shifts.count(&:positive?), max_rank_shift: shifts.max,
            max_abs_iq_change: iq.zip(base_iq).map { |a, b| (a - b).abs }.max,
            grade_changes: iq.zip(base_iq).count { |a, b| grade(a) != grade(b) }
          }
        end
      end
    end

    def draw_weights(alphas, seed)
      rng = Random.new(seed)
      Array.new(@samples) { Stats.dirichlet(alphas, rng) }
    end

    def monte_carlo(matrix, base_iq, weight_samples)
      n = @projects.size
      base_ranks = Stats.ordinal_ranks_desc(base_iq)
      base_grades = base_iq.map { |v| grade(v) }
      taus = []
      rank_draws = Array.new(n) { [] }
      rank_counts = Array.new(n) { Array.new(n, 0) }
      same_grade = Array.new(n, 0)

      weight_samples.each do |weights|
        iq = iq_values(matrix, weights)
        taus << Stats.kendall_tau_b(base_iq, iq)
        Stats.ordinal_ranks_desc(iq).each_with_index do |r, i|
          rank_draws[i] << r
          rank_counts[i][r - 1] += 1
        end
        iq.each_with_index { |v, i| same_grade[i] += 1 if grade(v) == base_grades[i] }
      end

      total = weight_samples.size.to_f
      {
        summary: {
          tau_mean: Stats.mean(taus), tau_median: Stats.percentile(taus, 0.5),
          tau_p05: Stats.percentile(taus, 0.05), tau_min: taus.min,
          share_tau_ge_09: taus.count { |t| t >= 0.9 } / total,
          share_tau_ge_08: taus.count { |t| t >= 0.8 } / total,
          share_identical: taus.count { |t| t >= 1 - 1e-12 } / total
        },
        projects: @projects.each_with_index.map do |p, i|
          draws = rank_draws[i]
          {
            name: p["name"], base_rank: base_ranks[i], base_grade: base_grades[i],
            rank_p05: Stats.percentile(draws, 0.05), rank_median: Stats.percentile(draws, 0.5),
            rank_p95: Stats.percentile(draws, 0.95), rank_min: draws.min, rank_max: draws.max,
            p_same_rank: rank_counts[i][base_ranks[i] - 1] / total, p_same_grade: same_grade[i] / total
          }
        end,
        rank_probability: rank_counts.map { |row| row.map { |c| c / total } }
      }
    end

    def variants(matrices, base_iq, uniform_weights)
      summary = []
      per_project = []

      matrices.each do |key, matrix|
        config = CONFIGURATIONS[key]
        iq = iq_values(matrix, @weights)
        shares = effective_shares(matrix, @weights)
        sds = matrix.transpose.map { |col| Stats.sd(col) }
        taus = uniform_weights.map { |w| Stats.kendall_tau_b(iq, iq_values(matrix, w)) }
        ranks = Stats.ordinal_ranks_desc(iq)

        summary << {
          key: key, label: config[:label],
          tau_vs_base: Stats.kendall_tau_b(base_iq, iq),
          iq_sd: Stats.sd(iq), iq_min: iq.min, iq_max: iq.max,
          grades_used: iq.map { |v| grade(v) }.uniq.size,
          size_rho: Stats.spearman(@projects.map { |p| p["loc"].to_f }, iq),
          mc_tau_mean: Stats.mean(taus), mc_tau_p05: Stats.percentile(taus, 0.05),
          component_sd: COMPONENTS.zip(sds).to_h,
          effective: shares && COMPONENTS.zip(shares).to_h
        }
        @projects.each_with_index do |p, i|
          per_project << { key: key, name: p["name"], scores: COMPONENTS.zip(matrix[i]).to_h, iq: iq[i], rank: ranks[i] }
        end
      end

      { summary: summary, projects: per_project }
    end
  end
end
