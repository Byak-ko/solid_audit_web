class ExperimentJob < ApplicationJob
  queue_as :default

  def perform(experiment_id)
    experiment = Experiment.find(experiment_id)
    experiment.update!(started_at: Time.current, finished_at: nil, error_message: nil)
    collect(experiment) if experiment.dataset.nil?
    analyze(experiment)
  rescue StandardError => e
    Rails.logger.error "[ExperimentJob] ##{experiment_id} failed: #{e.class}: #{e.message}"
    experiment&.update_columns(status: Experiment.statuses[:failed], error_message: e.message, current_project: nil,
                               finished_at: Time.current, updated_at: Time.current)
    broadcast(experiment)
  end

  private

  def collect(experiment)
    experiment.update!(status: :collecting, projects_done: 0, failures: [])
    collector = Research::Collector.new(owner: experiment.user, io: StringIO.new)
    entries = []

    experiment.projects.each_with_index do |project, i|
      experiment.update!(current_project: project["name"], projects_done: i)
      broadcast(experiment)
      entry = collector.collect_project(project)
      if entry
        entries << entry
      else
        experiment.update!(failures: experiment.failures + [ { "name" => project["name"], "error" => collector.last_error.to_s.truncate(300) } ])
      end
    end

    if entries.size < Experiment::MIN_PROJECTS
      raise "Only #{entries.size} of #{experiment.projects.size} repositories were analysed; at least #{Experiment::MIN_PROJECTS} are needed"
    end

    experiment.update!(dataset: collector.build_dataset(entries, manifest: "experiment ##{experiment.id}"),
                       projects_done: experiment.projects.size, current_project: nil)
  end

  def analyze(experiment)
    experiment.update!(status: :analyzing, current_project: nil)
    broadcast(experiment)
    result = Research::IqSensitivity.new(
      experiment.dataset,
      seed: experiment.setting(:seed), samples: experiment.setting(:samples),
      kappa: experiment.setting(:kappa), bootstrap: experiment.setting(:bootstrap)
    ).call
    experiment.update!(results: result, status: :completed, finished_at: Time.current)
    broadcast(experiment)
  end

  def broadcast(experiment)
    return unless experiment
    Turbo::StreamsChannel.broadcast_refresh_to("experiment_#{experiment.id}")
  rescue StandardError => e
    Rails.logger.warn "[ExperimentJob] broadcast failed: #{e.message}"
  end
end
