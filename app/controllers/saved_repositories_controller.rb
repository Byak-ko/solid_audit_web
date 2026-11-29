class SavedRepositoriesController < ApplicationController
  before_action :authenticate_user!

  def create
    analysis = current_user.analyses.find(params[:analysis_id])
    repo_name = analysis.project_name

    saved = current_user.saved_repositories.find_or_initialize_by(github_url: analysis.github_url)
    saved.name = repo_name
    saved.last_analyzed_at = analysis.created_at

    if saved.save
      redirect_back fallback_location: analysis_path(analysis), notice: "Repository saved!"
    else
      redirect_back fallback_location: analysis_path(analysis), alert: "Could not save repository"
    end
  end

  def destroy
    repo = current_user.saved_repositories.find(params[:id])
    repo.destroy
    redirect_to dashboard_path, notice: "Repository removed"
  end
end
