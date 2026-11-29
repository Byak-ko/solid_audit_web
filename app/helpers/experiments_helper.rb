module ExperimentsHelper
  COMPONENT_NAMES = {
    "sqale" => "SQALE debt", "ck" => "C&K metrics", "mi" => "Maintainability index",
    "security" => "Security", "halstead" => "Halstead"
  }.freeze

  METRIC_NAMES = {
    "loc" => "LOC", "wmc" => "WMC", "cbo" => "CBO", "lcom4" => "LCOM4", "dit" => "DIT", "rfc" => "RFC",
    "mi" => "MI", "halstead_bugs" => "Bugs (B)", "debt_minutes" => "Debt"
  }.freeze

  CONFIG_NAMES = {
    "B0" => "As in the system", "V1" => "C&K: mean over files", "V2" => "C&K: 90th percentile",
    "V3" => "Security scaled to size", "V4" => "Min–max normalisation", "V5" => "V1 + V3",
    "V6" => "C&K: thresholds of the sample", "V7" => "V6 + V3"
  }.freeze

  COMPONENT_COLORS = %w[petrol moss olive ochre clay].freeze

  def component_name(key)
    COMPONENT_NAMES.fetch(key.to_s, key.to_s)
  end

  COMPONENT_SHORT_NAMES = { "sqale" => "SQALE", "ck" => "C&K", "mi" => "MI", "security" => "Security", "halstead" => "Halstead" }.freeze

  SIZE_GROUP_NAMES = { "small" => "under 5k LOC", "medium" => "5k–20k LOC", "large" => "over 20k LOC" }.freeze

  def size_group_name(key)
    SIZE_GROUP_NAMES.fetch(key.to_s, key.to_s)
  end

  def component_short_name(key)
    COMPONENT_SHORT_NAMES.fetch(key.to_s, key.to_s)
  end

  def metric_name(key)
    METRIC_NAMES.fetch(key.to_s, key.to_s.upcase)
  end

  def config_name(key)
    CONFIG_NAMES.fetch(key.to_s, key.to_s)
  end

  def exp_num(value, digits = 1)
    return "–" if value.nil?
    number_with_precision(value, precision: digits, delimiter: ",")
  end

  def exp_pct(value, digits = 1)
    value.nil? ? "–" : "#{exp_num(value.to_f * 100, digits)} %"
  end

  def experiment_status_badge(experiment)
    css = { "pending" => "pending", "collecting" => "running", "analyzing" => "running", "completed" => "completed", "failed" => "failed" }
    content_tag(:span, experiment.status.humanize, class: "status-badge status-badge--#{css[experiment.status]}")
  end

  def correlation_cell_style(value)
    return "" if value.nil?
    v = value.to_f.clamp(-1, 1)
    alpha = (v.abs * 0.85).round(2)
    rgb = v.negative? ? "194, 99, 42" : "20, 83, 111"
    color = v.abs >= 0.55 ? "#ffffff" : "#1b1917"
    "background-color: rgba(#{rgb}, #{alpha}); color: #{color};"
  end

  def chart_spec(type, labels:, datasets:, **options)
    { type: type, labels: labels, datasets: datasets, options: options }.to_json
  end

  def weights_chart(result)
    rows = result[:contributions]
    chart_spec("bar", labels: rows.map { |c| component_name(c[:component]) },
               datasets: [ { label: "Nominal weight", data: rows.map { |c| (c[:nominal].to_f * 100).round(1) }, color: "gridStrong" },
                           { label: "Share of IQ variance", data: rows.map { |c| (c[:effective].to_f * 100).round(1) }, color: "petrol" } ],
               indexAxis: "y", suffix: " %")
  end

  def oat_chart(result)
    deltas = Research::IqSensitivity::DELTAS
    axis = (deltas.select(&:negative?) + [ 0.0 ] + deltas.select(&:positive?))
    datasets = Research::IqSensitivity::COMPONENTS.each_with_index.map do |c, i|
      points = result[:oat].select { |o| o[:component] == c.to_s }.to_h { |o| [ o[:delta].to_f, o[:tau].to_f.round(3) ] }
      { label: component_name(c), data: axis.map { |d| d.zero? ? 1.0 : points[d] }, color: COMPONENT_COLORS[i] }
    end
    low = result[:oat].map { |o| o[:tau].to_f }.min
    chart_spec("line", labels: axis.map { |d| d.zero? ? "0" : format("%+d %%", (d * 100).round) }, datasets: datasets,
               yMin: [ (low * 10).floor / 10.0, 0.8 ].min, yMax: 1, xTitle: "Change of one weight", yTitle: "Kendall τ with the base ranking")
  end

  def rank_range_chart(result)
    order = result[:baseline].sort_by { |b| b[:rank] }.map { |b| b[:name] }
    by_name = ->(sampler) { result[:montecarlo][sampler][:projects].index_by { |p| p[:name] } }
    local = by_name.(:local)
    uniform = by_name.(:uniform)
    chart_spec("bar", labels: order,
               datasets: [ { label: "Small random changes (90 % range)", data: order.map { |n| [ local[n][:rank_p05], local[n][:rank_p95] ] }, color: "petrol" },
                           { label: "Any weights (90 % range)", data: order.map { |n| [ uniform[n][:rank_p05], uniform[n][:rank_p95] ] }, color: "gridStrong" } ],
               indexAxis: "y", reverseX: true, xMin: 1, xMax: order.size, xTitle: "Place in the ranking (1 = best)")
  end

  def thresholds_chart(result)
    rows = result[:benchmark][:thresholds]
    chart_spec("bar", labels: rows.map { |t| metric_name(t[:metric]) },
               datasets: [ { label: "System thresholds", data: rows.map { |t| (t[:system_shares][:warning].to_f * 100).round(1) }, color: "gridStrong" },
                           { label: "Thresholds calibrated on the sample", data: rows.map { |t| (t[:calibrated_shares][:warning].to_f * 100).round(1) }, color: "petrol" } ],
               indexAxis: "y", suffix: " %", xTitle: "Files flagged “warning” or worse")
  end

  def size_chart(result)
    rows = result[:variants][:summary]
    chart_spec("bar", labels: rows.map { |v| "#{v[:key]} #{config_name(v[:key])}" },
               datasets: [ { label: "ρ(LOC, IQ)", data: rows.map { |v| v[:size_rho].to_f.round(2) }, color: "petrol" } ],
               indexAxis: "y", xMin: -1, xMax: 1, legend: false, xTitle: "Spearman ρ between project size and IQ")
  end

  def spread_chart(result)
    points = Research::IqSensitivity::COMPONENTS.each_with_index.flat_map do |c, i|
      result[:baseline].map { |b| { x: b[:scores][c].to_f, y: i, label: b[:name] } }
    end
    datasets = Research::IqSensitivity::COMPONENTS.each_with_index.map do |c, i|
      { label: component_name(c), data: points.select { |p| p[:y] == i }, color: COMPONENT_COLORS[i] }
    end
    chart_spec("scatter", labels: Research::IqSensitivity::COMPONENTS.map { |c| component_name(c) }, datasets: datasets,
               xMin: 0, xMax: 100, categoricalY: true, legend: false, xTitle: "Component score, 0–100")
  end
end
