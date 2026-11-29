class AnalysesController < ApplicationController
  MAX_UPLOAD_BYTES = SourceFetcher::ZipStrategy::MAX_BYTES
  MAX_GUEST_ANALYSES = 20

  before_action :authenticate_user!, only: :index

  rate_limit to: 10, within: 1.minute, only: :create,
             with: -> { redirect_to root_path, alert: "Too many analyses started in a short time. Please wait a minute and try again." }

  def index
    @analyses = current_user.analyses.order(created_at: :desc)
  end

  def show
    @analysis = find_analysis
    return redirect_to root_path, alert: "Analysis not found" unless @analysis

    respond_to do |format|
      format.html { load_report }
      format.json { render json: { status: @analysis.status, progress: @analysis.progress_percent } }
      format.csv do
        send_data FileMetricsCsv.generate(@analysis),
                  type: "text/csv",
                  filename: "#{@analysis.project_name.parameterize}-#{@analysis.id}-files.csv"
      end
    end
  end

  # Linear, print-ready version of the report: every section in order, no tabs,
  # charts at a fixed size. The browser's "Save as PDF" turns it into the export.
  def report
    @analysis = find_analysis
    return redirect_to root_path, alert: "Analysis not found" unless @analysis
    return redirect_to analysis_path(@analysis) unless @analysis.completed?

    load_report
    @all_violations = params[:violations] == "all"
    @auto_print = params[:print].present?
    render layout: "report"
  end

  def create
    source_kind = params[:source_kind].to_s == "zip" ? "zip" : "git"

    analysis =
      if source_kind == "zip"
        build_zip_analysis
      else
        build_git_analysis
      end

    return unless analysis

    if analysis.save
      track_guest_analysis(analysis) unless current_user
      AnalysisJob.perform_later(analysis.id)
      redirect_to analysis_path(analysis)
    else
      redirect_to root_path, alert: analysis.errors.full_messages.first || "Could not create analysis"
    end
  end

  private

  def load_report
    if @analysis.completed?
      @file_reports = @analysis.file_reports.order(debt_score: :desc)
      @violations = @analysis.violations.includes(:file_report).order(severity: :desc)
      @security_findings = @analysis.security_findings.includes(:file_report).order(severity: :desc, line: :asc)
      @consensus_files = @analysis.file_reports
                                  .where("consensus_count >= 2")
                                  .order(consensus_count: :desc, debt_minutes: :desc)
                                  .limit(10)
      @methodology_scores = {
        sqale: Quality::ComponentScores.sqale(@analysis.tdr_percent),
        ck: @analysis.ck_score.to_i,
        mi: @analysis.maintainability_index.to_i,
        halstead: @analysis.halstead_health.to_i
      }
      @uqi_breakdown = Quality::UnifiedQualityScore.breakdown(@analysis)

      @previous_analysis = @analysis.previous_analysis
      @comparison = build_comparison(@analysis, @previous_analysis) if @previous_analysis
    end
  end

  def build_git_analysis
    if params[:github_url].blank?
      redirect_to root_path, alert: "Please provide a GitHub URL"
      return nil
    end

    github_url = SourceFetcher::GitStrategy.normalize_url(params[:github_url])
    unless SourceFetcher::GitStrategy.valid_url?(github_url)
      redirect_to root_path, alert: "Enter a public GitHub repository URL like https://github.com/owner/repository"
      return nil
    end

    project_name = github_url.delete_prefix("https://github.com/")
    Analysis.new(
      source_kind: "git",
      github_url: github_url,
      project_name: project_name,
      status: :pending,
      user: current_user
    )
  end

  def build_zip_analysis
    upload = params[:zip_file]
    unless upload.respond_to?(:original_filename) && upload.respond_to?(:read)
      redirect_to root_path, alert: "Please choose a ZIP file to upload"
      return nil
    end

    unless upload.original_filename.to_s.downcase.end_with?(".zip")
      redirect_to root_path, alert: "Only .zip archives are supported"
      return nil
    end

    if upload.size > MAX_UPLOAD_BYTES
      redirect_to root_path, alert: "Archive exceeds the #{ActiveSupport::NumberHelper.number_to_human_size(MAX_UPLOAD_BYTES)} limit"
      return nil
    end

    stored_name = "#{SecureRandom.uuid}.zip"
    FileUtils.mkdir_p(SourceFetcher::ZipStrategy.upload_dir)
    target = SourceFetcher::ZipStrategy.upload_path(stored_name)

    File.open(target, "wb") do |f|
      upload.rewind
      IO.copy_stream(upload, f)
    end

    project_name = File.basename(upload.original_filename.to_s, ".zip")
    project_name = "uploaded archive" if project_name.blank?

    Analysis.new(
      source_kind: "zip",
      project_name: project_name,
      upload_filename: stored_name,
      status: :pending,
      user: current_user
    )
  end

  # Owned analyses are visible to their owner only; guest runs only to the
  # browser session that started them. Anything else is reported as not found.
  def find_analysis
    analysis = Analysis.find_by(id: params[:id])
    return nil unless analysis

    visible = analysis.user_id ? analysis.user_id == current_user&.id : guest_analysis?(analysis)
    visible ? analysis : nil
  end

  # Per-metric deltas between this analysis and the previous run of the same
  # repo. `lower_is_better` flips the sense of "improved" for debt-style metrics.
  def build_comparison(current, previous)
    [
      { label: "Unified Quality Index", current: current.unified_quality_score, previous: previous.unified_quality_score, unit: "", lower_is_better: false },
      { label: "Technical Debt Ratio",  current: current.tdr_percent&.round(1),  previous: previous.tdr_percent&.round(1),  unit: "%",   lower_is_better: true },
      { label: "Total debt",            current: current.debt_hours,             previous: previous.debt_hours,             unit: " hrs", lower_is_better: true },
      { label: "Violations",            current: current.total_violations,       previous: previous.total_violations,       unit: "",    lower_is_better: true },
      { label: "Security score",        current: current.security_score,         previous: previous.security_score,         unit: "/100", lower_is_better: false }
    ].map do |row|
      delta = row[:current].to_f - row[:previous].to_f
      improved = row[:lower_is_better] ? delta < 0 : delta > 0
      direction = delta.zero? ? :flat : (improved ? :up : :down)
      row.merge(delta: delta.round(1), direction: direction, arrow: delta.positive? ? "↑" : "↓")
    end
  end

  def track_guest_analysis(analysis)
    ids = Array(session[:guest_analysis_ids]) + [ analysis.id ]
    session[:guest_analysis_ids] = ids.last(MAX_GUEST_ANALYSES)
  end

  def guest_analysis?(analysis)
    return false unless analysis
    session[:guest_analysis_ids]&.include?(analysis.id)
  end
end
