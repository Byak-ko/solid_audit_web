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

  def track_guest_analysis(analysis)
    session[:guest_analysis_ids] ||= []
    session[:guest_analysis_ids] << analysis.id
  end

  def guest_analysis?(analysis)
    return false unless analysis
    session[:guest_analysis_ids]&.include?(analysis.id)
  end
end
