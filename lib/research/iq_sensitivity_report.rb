module Research
  # Turns the IqSensitivity result into files: machine-readable CSV tables, SVG
  # figures and a Ukrainian summary.md with every number the thesis needs.
  class IqSensitivityReport
    LABELS = IqSensitivity::COMPONENT_LABELS
    COMPONENTS = IqSensitivity::COMPONENTS
    CONFIGS = IqSensitivity::CONFIGURATIONS
    METRIC_LABELS = { "loc" => "LOC", "wmc" => "WMC", "cbo" => "CBO", "lcom4" => "LCOM4", "dit" => "DIT", "rfc" => "RFC",
                      "mi" => "MI", "halstead_bugs" => "B", "debt_minutes" => "Борг" }.freeze

    FIGURES = {
      "fig1_component_spread.svg" => "Розкид оцінок компонент IQ між проєктами вибірки (кожна точка — проєкт)",
      "fig2_nominal_vs_effective.svg" => "Номінальні ваги компонент і їхній ефективний внесок у розкид IQ",
      "fig3_oat.svg" => "Узгодженість рейтингу проєктів (τ Кендалла) при зміні ваги однієї компоненти",
      "fig4_rank_probability.svg" => "Імовірність місця проєкту в рейтингу при випадкових вагах (метод Монте-Карло)",
      "fig5_ck_aggregation.svg" => "Оцінка C&K проєкту за трьома способами агрегації файлових метрик",
      "fig6_iq_by_configuration.svg" => "Розкид IQ між проєктами за різних конфігурацій агрегації та нормування",
      "fig7_threshold_shares.svg" => "Частка файлів у зоні «увага» і гірше за порогами системи та порогами, відкаліброваними на вибірці",
      "fig8_metric_correlations.svg" => "Кореляції Спірмена між метриками файлів: без контролю обсягу та з контролем обсягу (частинні)",
      "fig9_size_bias.svg" => "Кореляція Спірмена між обсягом проєкту та IQ за різних конфігурацій"
    }.freeze

    def initialize(result, out_dir)
      @r = result
      @out = Pathname(out_dir)
    end

    def write
      FileUtils.mkdir_p(@out.join("figures"))
      write_tables
      write_figures
      @out.join("summary.md").write(summary)
      @out
    end

    private

    # ── CSV ───────────────────────────────────────────────────────────────

    def csv(name, header, rows)
      @out.join(name).write(SimpleCsv.dump(header, rows))
    end

    def write_tables
      csv("baseline.csv", %w[project kind files loc] + COMPONENTS.map(&:to_s) + %w[iq iq_rounded grade rank],
          @r[:baseline].map { |b| [ b[:name], b[:kind], b[:files], b[:loc], *b[:scores].values, b[:iq], b[:iq_int], b[:grade], b[:rank] ] })
      csv("reproduction.csv", %w[project component stored recomputed abs_diff],
          @r[:reproduction].map { |x| x.values_at(:name, :component, :stored, :recomputed, :diff) })
      csv("descriptive.csv", %w[component weight mean sd min max range distinct],
          @r[:descriptive].map { |d| d.values_at(:component, :weight, :mean, :sd, :min, :max, :range, :distinct) })
      csv("contributions.csv", %w[component nominal_weight effective_share ci95_low ci95_high sd weighted_sd_share],
          @r[:contributions].map { |c| c.values_at(:component, :nominal, :effective, :ci_low, :ci_high, :sd, :weighted_sd_share) })
      csv("oat.csv", %w[component delta new_weight kendall_tau projects_moved max_rank_shift max_abs_iq_change grade_changes],
          @r[:oat].map { |o| o.values_at(:component, :delta, :weight, :tau, :projects_moved, :max_rank_shift, :max_abs_iq_change, :grade_changes) })

      mc_summary = @r[:montecarlo].map do |sampler, mc|
        [ sampler, *mc[:summary].values_at(:tau_mean, :tau_median, :tau_p05, :tau_min, :share_tau_ge_09, :share_tau_ge_08, :share_identical) ]
      end
      csv("montecarlo_summary.csv", %w[sampler tau_mean tau_median tau_p05 tau_min share_tau_ge_0_9 share_tau_ge_0_8 share_identical], mc_summary)

      mc_projects = @r[:montecarlo].flat_map do |sampler, mc|
        mc[:projects].map { |p| [ sampler, *p.values_at(:name, :base_rank, :base_grade, :rank_p05, :rank_median, :rank_p95, :rank_min, :rank_max, :p_same_rank, :p_same_grade) ] }
      end
      csv("montecarlo_projects.csv", %w[sampler project base_rank base_grade rank_p05 rank_median rank_p95 rank_min rank_max p_same_rank p_same_grade], mc_projects)

      @r[:montecarlo].each do |sampler, mc|
        names = @r[:baseline].map { |b| b[:name] }
        csv("rank_probability_#{sampler}.csv", [ "project" ] + (1..names.size).map { |k| "rank_#{k}" },
            names.zip(mc[:rank_probability]).map { |n, row| [ n, *row ] })
      end

      csv("variants_summary.csv",
          %w[config label tau_vs_base iq_sd iq_min iq_max grades_used mc_tau_mean mc_tau_p05 size_rho] + COMPONENTS.map { |c| "sd_#{c}" } + COMPONENTS.map { |c| "effective_#{c}" },
          @r[:variants][:summary].map do |v|
            [ v[:key], v[:label], v[:tau_vs_base], v[:iq_sd], v[:iq_min], v[:iq_max], v[:grades_used], v[:mc_tau_mean], v[:mc_tau_p05], v[:size_rho],
              *v[:component_sd].values, *(v[:effective]&.values || Array.new(COMPONENTS.size)) ]
          end)
      csv("variants_projects.csv", %w[config project] + COMPONENTS.map(&:to_s) + %w[iq rank],
          @r[:variants][:projects].map { |v| [ v[:key], v[:name], *v[:scores].values, v[:iq], v[:rank] ] })
      csv("correlations.csv", [ "" ] + @r[:correlations][:labels],
          @r[:correlations][:labels].zip(@r[:correlations][:matrix]).map { |l, row| [ l, *row ] })
      write_benchmark_tables if @r[:benchmark]
    end

    # ── Figures ───────────────────────────────────────────────────────────

    def write_figures
      base = @r[:baseline]
      weights = @r[:weights]
      fig = ->(name, svg) { @out.join("figures", name).write(svg) }

      fig.("fig1_component_spread.svg", SvgCharts.strip_plot(
        COMPONENTS.map do |c|
          { label: "#{LABELS[c]} (w = #{pct(weights[c], 0)})", values: base.map { |b| { name: b[:name], value: b[:scores][c] } } }
        end,
        x_label: "Оцінка компоненти, 0–100 (більше — краще)"
      ))

      contributions = @r[:contributions]
      fig.("fig2_nominal_vs_effective.svg", SvgCharts.paired_bars(
        contributions.map { |c| LABELS[c[:component].to_sym] },
        context: { label: "Номінальна вага", values: contributions.map { |c| c[:nominal] * 100 } },
        focus: { label: "Ефективний внесок у дисперсію IQ", values: contributions.map { |c| (c[:effective] || 0) * 100 } },
        intervals: contributions.map { |c| c[:ci_low] && [ c[:ci_low] * 100, c[:ci_high] * 100 ] },
        x_label: "Частка, %"
      ))

      taus = @r[:oat].map { |o| o[:tau] }
      y_low = [ (taus.min * 10).floor / 10.0, 0.9 ].min
      fig.("fig3_oat.svg", SvgCharts.line_panels(
        COMPONENTS.map do |c|
          points = @r[:oat].select { |o| o[:component] == c.to_s }.map { |o| [ (o[:delta] * 100).round, o[:tau] ] }
          points = (points + [ [ 0, 1.0 ] ]).sort_by(&:first)
          { title: LABELS[c], points: points }
        end,
        x_ticks: [ -50, -25, 0, 25, 50 ], y_domain: [ y_low, 1.0 ],
        x_label: "Відносна зміна ваги компоненти δ (інші ваги перенормовано)", y_label: "τ Кендалла з базовим рейтингом"
      ))

      order = base.sort_by { |b| b[:rank] }
      idx = order.map { |b| base.index(b) }
      fig.("fig4_rank_probability.svg", SvgCharts.rank_heatmaps(
        [ { title: "Локальні збурення ваг (Діріхле, κ = #{@r[:meta][:kappa]})", matrix: idx.map { |i| @r[:montecarlo][:local][:rank_probability][i] } },
          { title: "Будь-які ваги (рівномірний Діріхле)", matrix: idx.map { |i| @r[:montecarlo][:uniform][:rank_probability][i] } } ],
        order.map { |b| b[:name] }, order.map { |b| b[:rank] }
      ))

      ck = ck_by_project
      fig.("fig5_ck_aggregation.svg", SvgCharts.dot_rows(
        order.map { |b| { label: b[:name], values: %w[B0 V1 V2].map { |k| ck[[ k, b[:name] ]] } } },
        [ { label: "Найгірший файл (як у системі)" }, { label: "Середнє по файлах" }, { label: "90-й перцентиль" } ],
        x_label: "Оцінка C&K проєкту, 0–100"
      ))

      by_config = @r[:variants][:projects].group_by { |v| v[:key] }
      fig.("fig6_iq_by_configuration.svg", SvgCharts.strip_plot(
        CONFIGS.map { |key, cfg| { label: "#{key}: #{cfg[:label]}", values: by_config[key].map { |v| { name: v[:name], value: v[:iq] } } } },
        x_label: "IQ проєкту, 0–100"
      ))
      write_benchmark_figures(fig) if @r[:benchmark]
    end

    def write_benchmark_tables
      b = @r[:benchmark]
      qs = MetricBenchmark::PERCENTILES
      csv("thresholds.csv",
          %w[metric] + qs.map { |q| "p#{(q * 100).round}" } + %w[system_warning system_critical calibrated_warning calibrated_critical
                                                          system_share_warning system_share_critical calibrated_share_warning calibrated_share_critical] +
            MetricBenchmark::SIZE_GROUPS.map { |g| "p90_#{g[:key]}" },
          b[:thresholds].map do |t|
            [ t[:metric], *qs.map { |q| t[:percentiles][MetricBenchmark.percentile_key(q)] }, t[:system][:warning], t[:system][:critical], t[:calibrated][:warning], t[:calibrated][:critical],
              t[:system_shares][:warning], t[:system_shares][:critical], t[:calibrated_shares][:warning], t[:calibrated_shares][:critical],
              *MetricBenchmark::SIZE_GROUPS.map { |g| t[:p90_by_size][g[:key].to_sym] } ]
          end)
      c = b[:correlations]
      { "pooled" => :pooled, "partial_loc" => :partial_loc, "median_per_project" => :median_per_project }.each do |suffix, key|
        csv("metric_correlations_#{suffix}.csv", [ "" ] + c[:labels], c[:labels].zip(c[key]).map { |l, row| [ l, *row ] })
      end
    end

    def write_benchmark_figures(fig)
      b = @r[:benchmark]
      metrics = b[:thresholds].map { |t| t[:metric].upcase }
      fig.("fig7_threshold_shares.svg", SvgCharts.paired_bars(
        metrics,
        context: { label: "Пороги системи", values: b[:thresholds].map { |t| t[:system_shares][:warning] * 100 } },
        focus: { label: "Пороги, відкалібровані на вибірці", values: b[:thresholds].map { |t| t[:calibrated_shares][:warning] * 100 } },
        x_label: "Частка файлів зі статусом “увага” або “критично”, %"
      ))
      c = b[:correlations]
      labels = c[:labels].map { |l| METRIC_LABELS.fetch(l, l) }
      fig.("fig8_metric_correlations.svg", SvgCharts.correlation_heatmaps(
        [ { title: "Кореляції по всіх файлах вибірки", matrix: c[:pooled] },
          { title: "Частинні кореляції з контролем обсягу (LOC)", matrix: c[:partial_loc] } ],
        labels
      ))
      summary = @r[:variants][:summary]
      fig.("fig9_size_bias.svg", SvgCharts.signed_bars(
        summary.map { |v| "#{v[:key]}: #{v[:label]}" }, summary.map { |v| v[:size_rho] },
        x_label: "ρ Спірмена між обсягом проєкту (LOC) та IQ"
      ))
    end

    def ck_by_project
      @r[:variants][:projects].to_h { |v| [ [ v[:key], v[:name] ], v[:scores][:ck] ] }
    end

    # ── summary.md ────────────────────────────────────────────────────────

    def num(v, digits = 1)
      return "—" if v.nil? || (v.is_a?(Float) && v.nan?)
      format("%.#{digits}f", v).tr(".", ",")
    end

    def pct(v, digits = 1)
      v.nil? ? "—" : "#{num(v * 100, digits)} %"
    end

    def table(header, rows)
      lines = [ "| #{header.join(' | ')} |", "|#{header.map { '---' }.join('|')}|" ]
      lines + rows.map { |row| "| #{row.join(' | ')} |" }
    end

    def summary
      m = @r[:meta]
      out = []
      out << "# Результати: чутливість інтегрального індексу якості (IQ)"
      out << ""
      out << "> Файл згенеровано автоматично (`bin/rails research:iq_sensitivity:analyze`). Не редагуйте його вручну — перезапустіть аналіз."
      out << ""
      out << "- Проєктів у вибірці: **#{m[:projects]}**; набір даних зібрано #{m[:dataset_created_at]}; версія аналізатора `#{m[:analyzer_version]}`."
      out << "- Seed генератора: #{m[:seed]}; симуляцій Монте-Карло: #{m[:samples]} на сценарій; концентрація κ = #{m[:kappa]}; бутстреп-вибірок: #{m[:bootstrap]}."
      out << "- Опорний розмір для варіанта «безпека з поправкою на розмір»: медіана вибірки #{num(m[:reference_kloc], 1)} тис. рядків."
      out << ""
      out.concat(section_reproduction, section_baseline, section_spread, section_contributions, section_oat,
                 section_montecarlo, section_variants, section_correlations, *(@r[:benchmark] ? [ section_thresholds, section_metric_correlations ] : []),
                 section_hypotheses, section_figures)
      out.join("\n") + "\n"
    end

    def section_reproduction
      max = @r[:reproduction].map { |x| x[:diff] }.max
      [ "## 0. Відтворюваність", "",
        "Перераховані з набору даних оцінки компонент і IQ порівняно зі збереженими системою. " \
        "Максимальне розходження: **#{num(max, 3)}** #{max.zero? ? '(розрахунок експерименту збігається з системою)' : '— ПЕРЕВІРТЕ reproduction.csv'}.", "" ]
    end

    def section_baseline
      rows = @r[:baseline].sort_by { |b| b[:rank] }.map do |b|
        [ b[:rank], b[:name], b[:kind] == "application" ? "застосунок" : "бібліотека", b[:files], b[:loc],
          *COMPONENTS.map { |c| num(b[:scores][c], 0) }, num(b[:iq], 1), b[:grade] ]
      end
      [ "## 1. Оцінки компонент (базова конфігурація)", "" ] +
        table([ "Місце", "Проєкт", "Тип", "Файлів", "LOC" ] + COMPONENTS.map { |c| LABELS[c] } + [ "IQ", "Оцінка" ], rows) + [ "" ]
    end

    def section_spread
      rows = @r[:descriptive].map do |d|
        name = d[:component] == "iq" ? "**IQ**" : LABELS[d[:component].to_sym]
        [ name, d[:component] == "iq" ? "—" : pct(d[:weight], 0), num(d[:mean]), num(d[:sd]), num(d[:min], 0), num(d[:max], 0), num(d[:range], 0), d[:distinct] ]
      end
      [ "## 2. Розкид компонент між проєктами", "" ] +
        table([ "Компонента", "Вага", "Середнє", "σ", "Мін", "Макс", "Розмах", "Різних значень" ], rows) + [ "" ]
    end

    def section_contributions
      rows = @r[:contributions].map do |c|
        ci = c[:ci_low] ? "#{pct(c[:ci_low])} … #{pct(c[:ci_high])}" : "—"
        [ LABELS[c[:component].to_sym], pct(c[:nominal], 0), pct(c[:effective]), ci, pct(c[:weighted_sd_share]) ]
      end
      [ "## 3. Номінальна вага проти ефективного внеску", "",
        "Ефективний внесок — частка дисперсії IQ між проєктами, яку дає компонента: wᵢ·Cov(Sᵢ, IQ) / Var(IQ); сума часток = 100 %. " \
        "Довірчий інтервал — перцентильний бутстреп за проєктами.", "" ] +
        table([ "Компонента", "Номінальна вага", "Ефективний внесок", "95 % ДІ", "Частка wᵢ·σᵢ" ], rows) + [ "" ]
    end

    def section_oat
      deltas = IqSensitivity::DELTAS
      rows = COMPONENTS.map do |c|
        cells = deltas.map do |d|
          o = @r[:oat].find { |x| x[:component] == c.to_s && x[:delta] == d }
          "#{num(o[:tau], 2)} (#{o[:max_rank_shift]}/#{o[:grade_changes]})"
        end
        [ LABELS[c], *cells ]
      end
      [ "## 4. Зміна ваги однієї компоненти (OAT)", "",
        "У клітинці: τ Кендалла з базовим рейтингом (максимальний зсув місця / кількість проєктів, що змінили літерну оцінку).", "" ] +
        table([ "Компонента" ] + deltas.map { |d| "#{d.positive? ? '+' : ''}#{(d * 100).round} %" }, rows) + [ "" ]
    end

    def section_montecarlo
      names = { local: "Локальні збурення (κ = #{@r[:meta][:kappa]})", uniform: "Будь-які ваги (рівномірний)" }
      rows = @r[:montecarlo].map do |sampler, mc|
        s = mc[:summary]
        [ names[sampler], num(s[:tau_mean], 3), num(s[:tau_median], 3), num(s[:tau_p05], 3), pct(s[:share_tau_ge_09]), pct(s[:share_tau_ge_08]), pct(s[:share_identical]) ]
      end
      local = @r[:montecarlo][:local][:projects]
      uniform = @r[:montecarlo][:uniform][:projects]
      project_rows = local.zip(uniform).sort_by { |l, _| l[:base_rank] }.map do |l, u|
        [ l[:name], l[:base_rank], l[:base_grade],
          "#{num(l[:rank_p05], 0)}–#{num(l[:rank_p95], 0)}", pct(l[:p_same_rank], 0), pct(l[:p_same_grade], 0),
          "#{num(u[:rank_p05], 0)}–#{num(u[:rank_p95], 0)}", pct(u[:p_same_rank], 0), pct(u[:p_same_grade], 0) ]
      end
      [ "## 5. Випадкові ваги (Монте-Карло)", "" ] +
        table([ "Сценарій", "Середнє τ", "Медіана τ", "5-й перцентиль τ", "P(τ ≥ 0,9)", "P(τ ≥ 0,8)", "Рейтинг без змін" ], rows) +
        [ "", "Стійкість місця кожного проєкту (90 % інтервал місця; імовірність зберегти місце та літерну оцінку):", "" ] +
        table([ "Проєкт", "Місце", "Оцінка", "Лок.: інтервал", "Лок.: те саме місце", "Лок.: та сама оцінка",
                "Рівн.: інтервал", "Рівн.: те саме місце", "Рівн.: та сама оцінка" ], project_rows) + [ "" ]
    end

    def section_variants
      summary = @r[:variants][:summary]
      rows = summary.map do |v|
        [ v[:key], v[:label], num(v[:tau_vs_base], 3), num(v[:iq_sd]), "#{num(v[:iq_min], 0)}–#{num(v[:iq_max], 0)}", v[:grades_used],
          num(v[:mc_tau_mean], 3), num(v[:component_sd][:ck]), num(v[:component_sd][:security]) ]
      end
      by_project = @r[:variants][:projects].group_by { |v| v[:name] }
      order = @r[:baseline].sort_by { |b| b[:rank] }.map { |b| b[:name] }
      iq_rows = order.map { |n| [ n, *CONFIGS.keys.map { |k| v = by_project[n].find { |x| x[:key] == k }; "#{num(v[:iq], 0)} (#{v[:rank]})" } ] }
      [ "## 6. Варіанти агрегації та нормування", "",
        "B0 — як у системі. V1/V2 — інша агрегація C&K по файлах; V3 — штраф безпеки з поправкою на розмір коду; " \
        "V4 — відносне мін–макс нормування кожної компоненти по вибірці; V5 — V1 і V3 разом. Ваги однакові для всіх конфігурацій.", "" ] +
        table([ "Код", "Конфігурація", "τ з B0", "σ(IQ)", "Діапазон IQ", "Літерних оцінок", "τ МК (сер.)", "σ C&K", "σ Безпеки" ], rows) +
        [ "", "IQ (місце) кожного проєкту за конфігураціями:", "" ] +
        table([ "Проєкт", *CONFIGS.keys ], iq_rows) + [ "" ]
    end

    def section_correlations
      labels = @r[:correlations][:labels].map { |l| l == "iq" ? "IQ" : LABELS[l.to_sym] }
      rows = labels.zip(@r[:correlations][:matrix]).map { |l, row| [ l, *row.map { |v| num(v, 2) } ] }
      [ "## 7. Кореляції між компонентами (Спірмен)", "" ] + table([ "" ] + labels, rows) + [ "" ]
    end

    def section_thresholds
      b = @r[:benchmark]
      rows = b[:thresholds].map do |t|
        [ t[:metric].upcase, *MetricBenchmark::PERCENTILES.map { |q| num(t[:percentiles][MetricBenchmark.percentile_key(q)], 0) },
          "#{t[:system][:warning]} / #{t[:system][:critical]}", "#{pct(t[:system_shares][:warning])} / #{pct(t[:system_shares][:critical])}",
          "#{t[:calibrated][:warning]} / #{t[:calibrated][:critical]}", "#{pct(t[:calibrated_shares][:warning])} / #{pct(t[:calibrated_shares][:critical])}",
          *MetricBenchmark::SIZE_GROUPS.map { |g| num(t[:p90_by_size][g[:key].to_sym], 0) } ]
      end
      groups = b[:size_groups].map { |g| "#{g[:label]} — #{g[:projects].size} проєктів, #{g[:files]} файлів" }
      [ "## 8. Емпіричні пороги метрик C&K", "",
        "Перцентилі файлових метрик з однаковою вагою кожного проєкту. Відкалібровані пороги — найменші цілі значення, за яких " \
        "«увага» і гірше припадає не більше ніж на #{pct(b[:target_shares][:warning], 0)} файлів, а «критично» — на #{pct(b[:target_shares][:critical], 0)}. " \
        "Групи за обсягом: #{groups.join('; ')}.", "" ] +
        table([ "Метрика", "P50", "P75", "P90", "Пороги системи", "Частка файлів (увага+ / критично)", "Відкалібровані пороги", "Частка файлів",
                *MetricBenchmark::SIZE_GROUPS.map { |g| "P90, #{g[:label]}" } ], rows) + [ "" ]
    end

    def section_metric_correlations
      c = @r[:benchmark][:correlations]
      labels = c[:labels].map { |l| METRIC_LABELS.fetch(l, l) }
      matrix = ->(key) { labels.zip(c[key]).map { |l, row| [ l, *row.map { |v| v.nil? ? "—" : num(v, 2) } ] } }
      [ "## 9. Кореляції між метриками файлів", "", "Спірмен по всіх #{@r[:benchmark][:files]} файлах:", "" ] +
        table([ "" ] + labels, matrix.(:pooled)) +
        [ "", "Частинні кореляції з контролем обсягу файлу (LOC):", "" ] + table([ "" ] + labels, matrix.(:partial_loc)) +
        [ "", "Медіана кореляцій по #{c[:projects_in_median]} проєктах, що мають щонайменше #{MetricBenchmark::MIN_FILES_PER_PROJECT} файлів:", "" ] +
        table([ "" ] + labels, matrix.(:median_per_project)) +
        [ "", "## 10. Зв’язок IQ з обсягом проєкту", "" ] +
        table([ "Код", "Конфігурація", "ρ(LOC, IQ)" ], @r[:variants][:summary].map { |v| [ v[:key], v[:label], num(v[:size_rho], 2) ] }) + [ "" ]
    end

    def section_hypotheses
      contributions = @r[:contributions].select { |c| c[:effective] }
      gap = contributions.max_by { |c| (c[:effective] - c[:nominal]).abs }
      local = @r[:montecarlo][:local][:summary]
      uniform = @r[:montecarlo][:uniform][:summary]
      oat25 = @r[:oat].select { |o| o[:delta].abs == 0.25 }
      ck = @r[:variants][:summary].to_h { |v| [ v[:key], v[:component_sd][:ck] ] }
      ck_distinct = @r[:variants][:projects].group_by { |v| v[:key] }.transform_values { |vs| vs.map { |v| v[:scores][:ck].round }.uniq.size }

      [ "## Показники для перевірки гіпотез і дослідницьких питань", "",
        "- **H1** (ефективні ваги компонент відрізняються від номінальних): найбільший розрив — #{LABELS[gap[:component].to_sym]}: " \
        "номінальна #{pct(gap[:nominal], 0)}, ефективна #{pct(gap[:effective])} (95 % ДІ #{pct(gap[:ci_low])} … #{pct(gap[:ci_high])}).",
        "- **H2** (рейтинг стійкий до помірної зміни ваг): при δ = ±25 % мінімальне τ = #{num(oat25.map { |o| o[:tau] }.min, 3)}, " \
        "максимальний зсув місця — #{oat25.map { |o| o[:max_rank_shift] }.max}; за локальних збурень P(τ ≥ 0,8) = #{pct(local[:share_tau_ge_08])}, " \
        "за довільних ваг — #{pct(uniform[:share_tau_ge_08])}.",
        "- **H3** (агрегація C&K «за найгіршим файлом» погано розрізняє проєкти): σ C&K = #{num(ck['B0'])} (#{ck_distinct['B0']} різних значень) " \
        "проти #{num(ck['V1'])} (#{ck_distinct['V1']}) для середнього по файлах і #{num(ck['V2'])} (#{ck_distinct['V2']}) для 90-го перцентиля.",
        *benchmark_hypotheses,
        "" ]
    end

    def benchmark_hypotheses
      b = @r[:benchmark] or return []
      shares = b[:thresholds].map { |t| [ t[:metric].upcase, t[:system_shares][:warning] ] }
      lo = shares.min_by(&:last)
      hi = shares.max_by(&:last)
      c = b[:correlations]
      loc = c[:labels].index("loc")
      size_of = ->(m) { c[:pooled][c[:labels].index(m)][loc] }
      partial = %w[mi halstead_bugs].flat_map { |m| i = c[:labels].index(m); %w[wmc cbo lcom4 dit rfc debt_minutes].map { |o| c[:partial_loc][i][c[:labels].index(o)].abs } }.max
      rho = @r[:variants][:summary].to_h { |v| [ v[:key], v[:size_rho] ] }
      [ "- **Q1** (наскільки рівномірно пороги C&K позначають файли): частка файлів зі статусом «увага» і гірше — від #{pct(lo[1])} (#{lo[0]}) до #{pct(hi[1])} (#{hi[0]}) " \
        "за цільової #{pct(b[:target_shares][:warning], 0)}.",
        "- **Q2** (наскільки MI і Халстед залежать від обсягу файлу): ρ(MI, LOC) = #{num(size_of.("mi"), 2)}, ρ(B, LOC) = #{num(size_of.("halstead_bugs"), 2)}; " \
        "після контролю обсягу найбільша |ρ| з метриками C&K і боргом — #{num(partial, 2)}.",
        "- **Q3** (чим зумовлений зв’язок IQ з розміром проєкту): ρ(LOC, IQ) = #{num(rho['B0'], 2)} у системі, #{num(rho['V3'], 2)} після нормування штрафу (V3), " \
        "#{num(rho['V7'], 2)} разом із відкаліброваними порогами (V7)." ]
    end

    def section_figures
      [ "## Рисунки", "" ] +
        FIGURES.map { |file, caption| "- `figures/#{file}` — #{caption}." } + [ "" ]
    end
  end
end
