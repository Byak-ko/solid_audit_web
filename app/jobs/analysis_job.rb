class AnalysisJob < ApplicationJob
  queue_as :default

  def perform(analysis_id)
    analysis = Analysis.find(analysis_id)
    Rails.logger.info "[AnalysisJob] Starting analysis ##{analysis.id} for #{analysis.github_url} | pid=#{Process.pid} thread=#{Thread.current.object_id}"
    started_at = Time.current

    analysis.update!(status: :running, current_step: "cloning", files_processed: 0)

    AnalysisRunner.new(analysis).call

    analysis.update!(status: :completed, current_step: nil, current_file: nil)
    elapsed = (Time.current - started_at).round(1)
    Rails.logger.info "[AnalysisJob] Analysis ##{analysis.id} completed in #{elapsed}s — Rating: #{analysis.rating}, TDR: #{analysis.tdr_percent}%"

    broadcast_completion(analysis)
  rescue SourceFetcher::FetchError => e
    Rails.logger.error "[AnalysisJob] FETCH FAILED for analysis ##{analysis_id}: #{e.message}"
    analysis&.update!(status: :failed, error_message: e.message, current_step: nil)
    broadcast_completion(analysis) if analysis
  rescue StandardError, SystemStackError, NoMemoryError, ScriptError => e
    elapsed = analysis ? (Time.current - started_at rescue "?") : "?"
    Rails.logger.error "[AnalysisJob] FAILED analysis ##{analysis_id} after #{elapsed}s: #{e.class}: #{e.message}"
    Rails.logger.error "[AnalysisJob] Backtrace:\n#{e.backtrace&.first(20)&.join("\n")}"
    analysis&.update!(status: :failed, error_message: "Analysis failed: #{e.class}: #{e.message}", current_step: nil)
    broadcast_completion(analysis) if analysis
  end

  private

  def broadcast_completion(analysis)
    Turbo::StreamsChannel.broadcast_replace_to(
      "analysis_#{analysis.id}",
      target: "analysis_progress",
      partial: "analyses/progress",
      locals: { analysis: analysis }
    )
  rescue => e
    Rails.logger.warn "[AnalysisJob] Final broadcast failed: #{e.message}"
  end
end
