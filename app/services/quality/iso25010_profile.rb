module Quality
  # Builds an ISO/IEC 25010 quality profile (5 characteristics, scored 0-100)
  # from already-persisted analysis data: violations, file_reports, security score.
  class Iso25010Profile
    CHARACTERISTICS = %w[maintainability analyzability modifiability reusability security].freeze

    LABELS = {
      "maintainability" => "Maintainability",
      "analyzability"   => "Analyzability",
      "modifiability"   => "Modifiability",
      "reusability"     => "Reusability",
      "security"        => "Security"
    }.freeze

    EXPLANATIONS = {
      "maintainability" => "Drag down by high TDR%, SRP violations, or oversized classes (WMC).",
      "analyzability"   => "Hurt by very large files, high cyclomatic complexity, or deep inheritance (DIT).",
      "modifiability"   => "Hurt by OCP/DIP violations and tight coupling (CBO).",
      "reusability"     => "Hurt by ISP violations (fat interfaces) and high coupling.",
      "security"        => "Driven directly by detected security findings."
    }.freeze

    def initialize(analysis)
      @analysis = analysis
    end

    def call
      reports = @analysis.file_reports.to_a
      counts = @analysis.violations.group(:principle).count
      total_files = [ reports.size, 1 ].max

      avg_loc   = average(reports, :loc)
      avg_wmc   = average(reports, :wmc)
      avg_cbo   = average(reports, :cbo)
      avg_dit   = average(reports, :dit)

      avg_cc = compute_avg_cc(reports)

      maintainability = blend(
        invert_linear(@analysis.tdr_percent.to_f, 0, 50),
        density_score(counts["srp"].to_i, total_files, density_per_100: 30),
        invert_linear(avg_wmc, 5, 25)
      )

      analyzability = blend(
        invert_linear(avg_loc, 80, 400),
        invert_linear(avg_cc, 1.0, 6.0),
        invert_linear(avg_dit, 2, 7)
      )

      modifiability = blend(
        density_score(counts["ocp"].to_i, total_files, density_per_100: 25),
        density_score(counts["dip"].to_i, total_files, density_per_100: 25),
        invert_linear(avg_cbo, 3, 15)
      )

      reusability = blend(
        density_score(counts["isp"].to_i, total_files, density_per_100: 20),
        invert_linear(avg_cbo, 3, 15)
      )

      security = (@analysis.security_score || 100).to_f.clamp(0, 100)

      scores = {
        "maintainability" => maintainability.round,
        "analyzability"   => analyzability.round,
        "modifiability"   => modifiability.round,
        "reusability"     => reusability.round,
        "security"        => security.round
      }

      weakest = scores.min_by { |_, v| v }

      {
        "scores"      => scores,
        "labels"      => LABELS,
        "weakest"     => weakest&.first,
        "weakest_score" => weakest&.last,
        "explanation" => EXPLANATIONS[weakest&.first] || ""
      }
    end

    private

    def average(reports, attribute)
      return 0.0 if reports.empty?
      values = reports.map { |r| r.public_send(attribute).to_f }
      values.sum / values.size
    end

    # avg_cc isn't stored on FileReport; estimate it from WMC vs method count
    # using the file's overall debt as a hint. Falls back to 1.0.
    def compute_avg_cc(reports)
      return 1.0 if reports.empty?
      wmcs = reports.map { |r| r.wmc.to_f }.reject(&:zero?)
      return 1.0 if wmcs.empty?
      ratio = wmcs.sum / wmcs.size / 8.0
      [ 1.0 + ratio, 10.0 ].min
    end

    # Returns 100 when value is at/below `good`, 0 when at/above `bad`,
    # linear interpolation in between.
    def invert_linear(value, good, bad)
      return 100.0 if value <= good
      return 0.0   if value >= bad
      100.0 * (1.0 - (value - good).to_f / (bad - good))
    end

    # Treats `count / files * 100` as a density and gives 100 at 0 density,
    # 0 at `density_per_100`.
    def density_score(count, files, density_per_100:)
      density = (count.to_f / files) * 100.0
      invert_linear(density, 0, density_per_100)
    end

    # Equal-weight average of factor scores.
    def blend(*scores)
      vals = scores.compact
      return 0.0 if vals.empty?
      (vals.sum / vals.size.to_f).clamp(0, 100)
    end
  end
end
