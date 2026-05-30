module Quality
  # Builds a prioritised list of refactoring "actions" — groups of related
  # findings that share a remediation strategy. Each action carries its
  # estimated debt-reduction (minutes), effort (hours) and the ratio used to
  # rank it. Persists as JSON on Analysis so the show page is a pure read.
  class ImprovementReport
    PRINCIPLE_TITLES = {
      "srp" => "Refactor classes that violate the Single Responsibility Principle",
      "ocp" => "Eliminate Open/Closed violations (replace conditionals with polymorphism)",
      "lsp" => "Fix Liskov Substitution problems in subclass hierarchies",
      "isp" => "Split fat interfaces / modules to satisfy the Interface Segregation Principle",
      "dip" => "Invert dependencies — depend on abstractions, not concretes"
    }.freeze

    PRINCIPLE_DESCRIPTIONS = {
      "srp" => "Identify the largest classes and extract cohesive responsibilities into smaller objects.",
      "ocp" => "Replace conditional dispatch (case/if-elsif on type) with polymorphic objects and a small registry.",
      "lsp" => "Audit subclasses that strengthen preconditions or weaken postconditions and align them with the parent contract.",
      "isp" => "Break monolithic modules into role-based interfaces; clients should depend only on what they use.",
      "dip" => "Inject collaborators instead of instantiating concretes inside business classes."
    }.freeze

    SECURITY_TITLES = {
      "hardcoded_secret" => "Remove hardcoded secrets",
      "dangerous_method" => "Replace dangerous runtime/shell calls",
      "sql_injection"    => "Fix SQL injection risks",
      "mass_assignment"  => "Adopt strong parameters everywhere"
    }.freeze

    # Effort estimates in hours per security finding kind.
    SECURITY_EFFORT_HOURS = {
      "hardcoded_secret" => 0.5,
      "dangerous_method" => 1.0,
      "sql_injection"    => 1.0,
      "mass_assignment"  => 0.5
    }.freeze

    # Approximate debt-reduction value per finding kind, in minutes,
    # used to rank against SOLID actions on the same scale.
    SECURITY_DEBT_MINUTES = {
      "hardcoded_secret" => 90,
      "dangerous_method" => 90,
      "sql_injection"    => 90,
      "mass_assignment"  => 60
    }.freeze

    def initialize(analysis)
      @analysis = analysis
    end

    def call
      actions = build_actions
      ranked = actions.sort_by { |a| -a["ratio"] }
      top = ranked.first(3)

      reduction_minutes = top.sum { |a| a["debt_reduction_minutes"] }
      projected = projected_rating(reduction_minutes)

      {
        "current_rating"   => @analysis.rating,
        "projected_rating" => projected,
        "actions"          => ranked.first(5)
      }
    end

    private

    def build_actions
      actions = []
      actions.concat(solid_actions)
      actions.concat(security_actions)
      actions
    end

    def solid_actions
      counts  = @analysis.violations.group(:principle).count
      minutes = @analysis.violations.group(:principle).sum(:remediation_minutes)

      counts.map do |principle, count|
        next if count.to_i.zero?
        principle = principle.to_s
        debt_minutes = minutes[principle].to_i
        effort_hours = (debt_minutes / 60.0).round(1)

        action(
          title: PRINCIPLE_TITLES[principle] || "Address #{principle.upcase} violations",
          description: PRINCIPLE_DESCRIPTIONS[principle] || "Refactor flagged code to comply with #{principle.upcase}.",
          category: principle,
          count: count.to_i,
          debt_minutes: debt_minutes,
          effort_hours: effort_hours
        )
      end.compact
    end

    def security_actions
      grouped = @analysis.security_findings.group(:kind).count
      grouped.map do |kind, count|
        kind = kind.to_s
        next if count.to_i.zero?

        per_effort = SECURITY_EFFORT_HOURS[kind] || 0.5
        per_debt   = SECURITY_DEBT_MINUTES[kind] || 60
        debt_minutes = per_debt * count.to_i
        effort_hours = (per_effort * count.to_i).round(1)

        action(
          title: SECURITY_TITLES[kind] || "Resolve #{kind.humanize.downcase} findings",
          description: SecurityAnalyzer::RECOMMENDATIONS[kind.to_sym] || "",
          category: "security:#{kind}",
          count: count.to_i,
          debt_minutes: debt_minutes,
          effort_hours: effort_hours
        )
      end.compact
    end

    def action(title:, description:, category:, count:, debt_minutes:, effort_hours:)
      effort = [ effort_hours, 0.5 ].max
      ratio = debt_minutes.to_f / effort
      impact_pct = impact_percentage(debt_minutes)
      {
        "title"        => title,
        "description"  => description,
        "category"     => category,
        "count"        => count,
        "debt_reduction_minutes" => debt_minutes,
        "effort_hours" => effort_hours,
        "ratio"        => ratio.round(1),
        "impact_pct"   => impact_pct,
        # Backwards compatibility for older analyses; same value as impact_pct.
        "rating_points" => impact_pct
      }
    end

    # Share (%) of the project's total debt that this single action would
    # eliminate. Far more interpretable than a raw "points" number and scales
    # naturally on the priority-matrix scatter plot regardless of repo size.
    def impact_percentage(debt_minutes)
      total = @analysis.total_debt_minutes.to_i
      return 0.0 if total <= 0
      ((debt_minutes.to_f / total) * 100).round(1)
    end

    def projected_rating(reduction_minutes)
      total_loc = @analysis.file_reports.sum(:loc).to_i
      return @analysis.rating if total_loc.zero?

      development_cost = total_loc * Debt::DebtCalculator::DEVELOPMENT_COST_PER_LOC_MINUTES
      remaining_debt = [ @analysis.total_debt_minutes.to_i - reduction_minutes, 0 ].max
      new_tdr = development_cost > 0 ? (remaining_debt.to_f / development_cost) * 100 : 0

      Debt::DebtCalculator::RATING_THRESHOLDS.each do |rating, threshold|
        return rating if new_tdr <= threshold
      end
      "E"
    end
  end
end
