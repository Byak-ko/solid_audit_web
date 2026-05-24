class Analysis < ApplicationRecord
  belongs_to :user, optional: true
  has_many :file_reports, dependent: :destroy
  has_many :violations, through: :file_reports
  has_many :security_findings, through: :file_reports

  enum :status, { pending: 0, running: 1, completed: 2, failed: 3 }

  SOURCE_KINDS = %w[git zip].freeze

  validates :source_kind, inclusion: { in: SOURCE_KINDS }
  validates :github_url, presence: true, if: -> { source_kind == "git" }

  STEP_LABELS = {
    "cloning"        => "Acquiring source",
    "parsing"        => "Parsing Ruby files",
    "metrics"        => "Calculating metrics",
    "violations"     => "Detecting violations",
    "security"       => "Scanning for security issues",
    "debt"           => "Calculating debt",
    "quality"        => "Building ISO/IEC 25010 profile",
    "ai_suggestions" => "Generating AI suggestions",
    "ai_summary"     => "Generating AI summary"
  }.freeze

  STEP_ORDER = STEP_LABELS.keys.freeze

  def debt_hours
    (total_debt_minutes.to_i / 60.0).round(1)
  end

  def rating_color
    case rating
    when "A" then "green"
    when "B" then "lime"
    when "C" then "yellow"
    when "D" then "orange"
    when "E" then "red"
    else "gray"
    end
  end

  def violations_by_principle
    violations.group(:principle).count
  end

  def top_files_by_debt(limit = 10)
    file_reports.order(debt_score: :desc).limit(limit)
  end

  def progress_percent
    return 100 if completed? || failed?
    return 0 unless current_step

    idx = STEP_ORDER.index(current_step) || 0
    ((idx.to_f / STEP_ORDER.size) * 100).round
  end

  def step_status(step)
    return :completed if completed?
    return :failed if failed?

    current_idx = STEP_ORDER.index(current_step) || -1
    step_idx = STEP_ORDER.index(step) || 0

    if step_idx < current_idx
      :done
    elsif step_idx == current_idx
      :active
    else
      :pending
    end
  end

  def estimated_rating
    return rating if completed?
    return nil unless total_debt_minutes && total_debt_minutes > 0

    rating
  end

  def security_rating_color
    case security_rating
    when "S:A" then "green"
    when "S:B" then "lime"
    when "S:C" then "yellow"
    when "S:D" then "orange"
    when "S:E" then "red"
    else "gray"
    end
  end

  def display_source
    source_kind == "zip" ? (upload_filename.presence || "Uploaded archive") : github_url
  end
end
