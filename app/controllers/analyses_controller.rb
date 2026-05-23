class AnalysesController < ApplicationController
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
    end
  end

  def create
    github_url = params[:github_url].to_s.strip
    project_name = github_url.split("/").last(2).join("/")

    analysis = Analysis.new(
      github_url: github_url,
      project_name: project_name,
      status: :pending,
      user: current_user
    )

    if analysis.save
      track_guest_analysis(analysis) unless current_user
      AnalysisJob.perform_later(analysis.id)
      redirect_to analysis_path(analysis)
    else
      redirect_to root_path, alert: "Invalid GitHub URL"
    end
  end

  private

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
