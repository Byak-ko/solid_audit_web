class AnalysesController < ApplicationController
  MAX_UPLOAD_BYTES = 50 * 1024 * 1024

  before_action :authenticate_user!, only: :index

  def index
    @analyses = current_user.analyses.order(created_at: :desc)
  end

  def show
    @analysis = find_analysis
    return redirect_to root_path, alert: "Analysis not found" unless @analysis

    if @analysis.completed?
      @file_reports = @analysis.file_reports.order(debt_score: :desc)
      @violations = @analysis.violations.includes(:file_report).order(severity: :desc)
      @security_findings = @analysis.security_findings.includes(:file_report).order(severity: :desc, line: :asc)
      @consensus_files = @analysis.file_reports
                                  .where("consensus_count >= 2")
                                  .order(consensus_count: :desc, debt_minutes: :desc)
                                  .limit(10)
      @methodology_scores = {
        sqale: [ 100 - @analysis.tdr_percent.to_f, 0 ].max.round,
        ck: @analysis.ck_score.to_i,
        mi: @analysis.maintainability_index.to_i,
        halstead: @analysis.halstead_health.to_i
      }
      @uqi_breakdown = Quality::UnifiedQualityScore.breakdown(@analysis)

      @previous_analysis = @analysis.previous_analysis
      @comparison = build_comparison(@analysis, @previous_analysis) if @previous_analysis
    end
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

  def build_git_analysis
    github_url = params[:github_url].to_s.strip
    if github_url.blank?
      redirect_to root_path, alert: "Please provide a GitHub URL"
      return nil
    end

    project_name = github_url.split("/").last(2).join("/")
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
      redirect_to root_path, alert: "Archive exceeds 50 MB limit"
      return nil
    end

    stored_name = "#{SecureRandom.uuid}.zip"
    uploads_dir = Rails.root.join("tmp", "analyses", "uploads")
    FileUtils.mkdir_p(uploads_dir)
    target = uploads_dir.join(stored_name)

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

  def find_analysis
    Analysis.find_by(id: params[:id])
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
      row.merge(delta: delta.round(1), direction: direction)
    end
  end

  def track_guest_analysis(analysis)
    session[:guest_analysis_ids] ||= []
    session[:guest_analysis_ids] << analysis.id
  end

  def guest_analysis?(analysis)
    return false unless analysis
    session[:guest_analysis_ids]&.include?(analysis.id)
  end
end
