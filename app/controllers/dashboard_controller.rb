class DashboardController < ApplicationController
  before_action :authenticate_user!

  def show
    @analyses = current_user.analyses.where(status: :completed).order(created_at: :desc)
    @total_analyses = @analyses.count
    @average_rating = compute_average_rating
    @most_problematic = most_problematic_principle
    @tdr_history = @analyses.limit(10).pluck(:project_name, :tdr_percent)
    @uqi_history = @analyses.where.not(unified_quality_score: nil)
                            .limit(10).pluck(:project_name, :unified_quality_score)
    @average_uqi = compute_average_uqi
    @saved_repositories = current_user.saved_repositories.order(last_analyzed_at: :desc)
    @recent_analyses = current_user.analyses.order(created_at: :desc).limit(5)
  end

  private

  def compute_average_rating
    ratings = @analyses.pluck(:rating).compact
    return "N/A" if ratings.empty?

    score_map = { "A" => 5, "B" => 4, "C" => 3, "D" => 2, "E" => 1 }
    reverse_map = { 5 => "A", 4 => "B", 3 => "C", 2 => "D", 1 => "E" }
    avg = ratings.sum { |r| score_map[r] || 0 }.to_f / ratings.size
    reverse_map[avg.round] || "C"
  end

  def compute_average_uqi
    scores = @analyses.where.not(unified_quality_score: nil).pluck(:unified_quality_score)
    return "N/A" if scores.empty?
    (scores.sum.to_f / scores.size).round
  end

  def most_problematic_principle
    counts = Violation.joins(file_report: :analysis)
      .where(analyses: { user_id: current_user.id, status: :completed })
      .group(:principle).count
    counts.max_by { |_, v| v }&.first&.upcase || "N/A"
  end
end
