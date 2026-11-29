class Analysis < ApplicationRecord
  belongs_to :user, optional: true
  has_many :file_reports, dependent: :destroy
  has_many :violations, through: :file_reports
  has_many :security_findings, through: :file_reports

  enum :status, { pending: 0, running: 1, completed: 2, failed: 3 }

  SOURCE_KINDS = %w[git zip].freeze

  validates :source_kind, inclusion: { in: SOURCE_KINDS }
  validates :github_url, presence: true, if: -> { source_kind == "git" }
  validate :github_url_points_to_repository, if: -> { source_kind == "git" && github_url.present? }

  STEP_LABELS = {
    "cloning"        => "Acquiring source",
    "parsing"        => "Parsing Ruby files",
    "metrics"        => "Calculating metrics",
    "violations"     => "Detecting violations",
    "security"       => "Scanning for security issues",
    "debt"           => "Calculating debt",
    "quality"        => "Building ISO/IEC 25010 profile"
  }.freeze

  STEP_ORDER = STEP_LABELS.keys.freeze

  GRADE_COLORS = { "A" => "green", "B" => "lime", "C" => "yellow", "D" => "orange", "E" => "red" }.freeze

  def debt_hours
    (total_debt_minutes.to_i / 60.0).round(1)
  end

  def rating_color
    GRADE_COLORS.fetch(rating, "gray")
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

  def security_rating_color
    GRADE_COLORS.fetch(security_rating.to_s.delete_prefix("S:"), "gray")
  end

  def display_source
    source_kind == "zip" ? (upload_filename.presence || "Uploaded archive") : github_url
  end

  # --- Unified Quality Index ---------------------------------------------

  def unified_grade
    Quality::UnifiedQualityScore.grade_for(unified_quality_score)
  end

  def unified_grade_color
    GRADE_COLORS.fetch(unified_grade, "gray")
  end

  # --- Same-repo history / comparison ------------------------------------

  # Stable identifier for "the same project" across re-analyses. Git repos key
  # on their URL; uploaded archives key on the (user-supplied) project name.
  def repo_key
    source_kind == "git" ? github_url.presence : "zip:#{project_name}"
  end

  # The most recent completed analysis of the same repo, by the same owner,
  # that ran before this one — or nil if this is the first run.
  def previous_analysis
    return nil if repo_key.blank?

    scope = self.class
                .completed
                .where(user_id: user_id, source_kind: source_kind)
                .where.not(id: id)
                .where(created_at: ...created_at)
                .order(created_at: :desc)

    scope = source_kind == "git" ? scope.where(github_url: github_url) : scope.where(project_name: project_name)
    scope.first
  end

  private

  def github_url_points_to_repository
    return if SourceFetcher::GitStrategy.valid_url?(github_url)

    errors.add(:github_url, "must be a GitHub repository URL like https://github.com/owner/repository")
  end
end
