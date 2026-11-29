class Violation < ApplicationRecord
  belongs_to :file_report

  enum :severity, { low: 0, medium: 1, high: 2, critical: 3 }

  PRINCIPLES = %w[srp ocp lsp isp dip].freeze

  validates :principle, inclusion: { in: PRINCIPLES }

  def remediation_hours
    (remediation_minutes.to_i / 60.0).round(1)
  end
end
