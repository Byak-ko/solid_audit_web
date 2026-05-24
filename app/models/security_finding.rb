class SecurityFinding < ApplicationRecord
  belongs_to :file_report

  enum :severity, { medium: 0, high: 1, critical: 2 }

  KINDS = %w[hardcoded_secret dangerous_method sql_injection mass_assignment].freeze

  validates :kind, inclusion: { in: KINDS }
  validates :description, presence: true

  KIND_LABELS = {
    "hardcoded_secret"  => "Hardcoded Secret",
    "dangerous_method"  => "Dangerous Method",
    "sql_injection"     => "SQL Injection Risk",
    "mass_assignment"   => "Mass Assignment"
  }.freeze

  def kind_label
    KIND_LABELS[kind] || kind.to_s.humanize
  end

  def severity_color
    case severity
    when "critical" then "red"
    when "high"     then "orange"
    when "medium"   then "yellow"
    else "gray"
    end
  end
end
