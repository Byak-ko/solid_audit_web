require "test_helper"

class ResearchMetricBenchmarkTest < ActiveSupport::TestCase
  def file(wmc, loc: 100)
    { "loc" => loc, "wmc" => wmc, "cbo" => 1, "lcom4" => 1, "dit" => 0, "rfc" => wmc * 2, "mi" => 100 - loc / 10.0,
      "halstead_bugs" => loc / 100.0, "debt_minutes" => wmc }
  end

  def projects
    small = { "name" => "small", "loc" => 1_000, "file_reports" => (1..10).map { |w| file(w, loc: w * 10) } }
    big = { "name" => "big", "loc" => 30_000, "file_reports" => [ file(100, loc: 500), file(200, loc: 900) ] }
    [ small, big ]
  end

  test "every project weighs the same when thresholds are calibrated" do
    bands = Research::MetricBenchmark.calibrated_thresholds(projects)[:wmc]

    assert_equal 201, bands[:warning]
    assert_equal 202, bands[:critical]
  end

  test "shares of flagged files follow the system thresholds" do
    row = Research::MetricBenchmark.new(projects).call[:thresholds].find { |t| t[:metric] == "wmc" }

    assert_in_delta 0.5 + 0.05, row[:system_shares][:warning], 1e-9
    assert_in_delta 0.5, row[:system_shares][:critical], 1e-9
    assert_equal 200.0, row[:p90_by_size][:large]
    assert_nil row[:p90_by_size][:medium]
  end

  test "partial correlation removes the shared dependence on size" do
    c = Research::MetricBenchmark.new(projects).call[:correlations]
    mi = c[:labels].index("mi")
    loc = c[:labels].index("loc")

    assert_in_delta(-1.0, c[:pooled][mi][loc], 1e-9)
    assert_nil c[:partial_loc][mi][loc]
  end

  test "status score uses the given bands" do
    bands = { warning: 5, critical: 10 }

    assert_equal 100, Research::MetricBenchmark.status_score(4, bands)
    assert_equal 60, Research::MetricBenchmark.status_score(5, bands)
    assert_equal 20, Research::MetricBenchmark.status_score(10, bands)
  end
end

class ResearchHypothesesTest < ActiveSupport::TestCase
  test "hypotheses get verdicts and research questions get findings on the thesis dataset" do
    dataset = JSON.parse(Rails.root.join("research", "iq_sensitivity", "data", "dataset.json").read)
    result = Research::IqSensitivity.new(dataset, samples: 300, bootstrap: 100).call
    stored = JSON.parse(result.to_json).deep_symbolize_keys
    verdicts = Research::Hypotheses.new(stored).call

    assert_equal %w[H1 H2 H3 Q1 Q2 Q3], verdicts.map(&:code)
    assert verdicts.first(3).all? { |v| [ true, false ].include?(v.supported) && v.evidence.present? }
    assert verdicts.last(3).all? { |v| v.supported.nil? && v.evidence.present? }
  end
end
