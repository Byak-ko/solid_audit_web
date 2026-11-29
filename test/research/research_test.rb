require "test_helper"

class ResearchStatsTest < ActiveSupport::TestCase
  S = Research::Stats

  test "Kendall tau-b on a textbook example without ties" do
    # 6 concordant, 4 discordant pairs out of 10
    assert_in_delta 0.2, S.kendall_tau_b([ 1, 2, 3, 4, 5 ], [ 3, 4, 1, 2, 5 ]), 1e-12
  end

  test "Kendall tau-b corrects for ties" do
    # C = 2, D = 0, one tied pair in x: 2 / sqrt((3 - 1) * 3)
    assert_in_delta 2 / Math.sqrt(6), S.kendall_tau_b([ 1, 1, 2 ], [ 1, 2, 3 ]), 1e-12
  end

  test "average ranks share tied positions" do
    assert_equal [ 1.0, 2.5, 2.5, 4.0 ], S.average_ranks([ 10, 20, 20, 30 ])
  end

  test "ordinal descending ranks put the highest value first" do
    assert_equal [ 3, 1, 2 ], S.ordinal_ranks_desc([ 5, 9, 7 ])
  end

  test "Spearman is 1 for any monotone relation" do
    assert_in_delta 1.0, S.spearman([ 1, 2, 3, 4 ], [ 1, 8, 27, 64 ]), 1e-12
  end

  test "percentile interpolates like R type 7" do
    assert_in_delta 2.5, S.percentile([ 1, 2, 3, 4 ], 0.5), 1e-12
    assert_in_delta 3.7, S.percentile([ 1, 2, 3, 4 ], 0.9), 1e-12
  end

  test "Dirichlet draws are on the simplex and centred on alpha / sum" do
    rng = Random.new(1)
    alphas = [ 15.0, 12.5, 10.0, 7.5, 5.0 ]
    draws = Array.new(4000) { S.dirichlet(alphas, rng) }

    assert draws.all? { |d| (d.sum - 1).abs < 1e-9 && d.all?(&:positive?) }
    draws.transpose.each_with_index do |col, i|
      assert_in_delta alphas[i] / alphas.sum, S.mean(col), 0.01
    end
  end
end

class IqSensitivityTest < ActiveSupport::TestCase
  def dataset
    files = ->(wmc, mi) { [ { "wmc" => wmc, "cbo" => 2, "lcom4" => 1, "dit" => 1, "rfc" => 10, "mi" => mi, "loc" => 100, "halstead_bugs" => 0.1 } ] }
    project = lambda do |name, tdr, wmc, mi, critical|
      counts = { "critical" => critical, "high" => 0, "medium" => 0 }
      entry = { "name" => name, "kind" => "library", "files" => 1, "loc" => 100, "tdr_percent" => tdr,
                "security_counts" => counts, "file_reports" => files.(wmc, mi) }
      scores = {
        "sqale" => Quality::ComponentScores.sqale(tdr),
        "ck" => Quality::ComponentScores.ck([ Research::IqSensitivity::FileRow.new(wmc: wmc, cbo: 2, lcom4: 1, dit: 1, rfc: 10) ]),
        "mi" => Quality::ComponentScores.mi([ mi ]),
        "security" => Quality::ComponentScores.security(critical: critical),
        "halstead" => Quality::ComponentScores.halstead(0.1, 100)
      }
      iq = Quality::UnifiedQualityScore::WEIGHTS.sum { |k, w| scores[k.to_s] * w }.round
      entry.merge("scores" => scores, "uqi" => iq)
    end

    {
      "weights" => Quality::UnifiedQualityScore::WEIGHTS.transform_keys(&:to_s),
      "projects" => [
        project.("a", 2, 5, 70, 0), project.("b", 8, 15, 50, 1),
        project.("c", 15, 25, 40, 3), project.("d", 4, 12, 60, 5)
      ]
    }
  end

  setup do
    @result = Research::IqSensitivity.new(dataset, samples: 300, bootstrap: 100).call
  end

  test "baseline reproduces the production IQ exactly" do
    assert_equal 0, @result[:reproduction].map { |r| r[:diff] }.max
  end

  test "effective shares decompose the whole IQ variance" do
    assert_in_delta 1.0, @result[:contributions].sum { |c| c[:effective] }, 1e-9
  end

  test "perturbed weights still sum to one" do
    experiment = Research::IqSensitivity.new(dataset)
    weights = experiment.send(:perturb, [ 0.3, 0.25, 0.2, 0.15, 0.1 ], 0, 0.5)

    assert_in_delta 1.0, weights.sum, 1e-12
    assert_in_delta 0.45, weights[0], 1e-12
  end

  test "rank probabilities form a distribution per project" do
    @result[:montecarlo][:uniform][:rank_probability].each { |row| assert_in_delta 1.0, row.sum, 1e-9 }
  end

  test "the base configuration agrees with itself" do
    base = @result[:variants][:summary].find { |v| v[:key] == "B0" }
    assert_in_delta 1.0, base[:tau_vs_base], 1e-12
  end
end
