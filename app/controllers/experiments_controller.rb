class ExperimentsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_experiment, only: %i[show destroy reanalyze repeat download]

  rate_limit to: 5, within: 1.minute, only: %i[create repeat import_thesis],
             with: -> { redirect_to experiments_path, alert: "Too many experiments started in a short time. Please wait a minute." }

  def index
    @experiments = current_user.experiments.order(created_at: :desc)
  end

  def new
    source = current_user.experiments.find_by(id: params[:from])
    projects = source&.projects || (params[:preset] == "thesis" ? Experiment.thesis_projects : [])
    @experiment = Experiment.new(name: source ? "#{source.name} (copy)" : default_name(params[:preset]),
                                 settings: (source&.settings || Experiment::DEFAULT_SETTINGS).dup)
    @projects_text = Experiment.projects_text(projects)
  end

  def create
    @projects_text = params.dig(:experiment, :projects_text).to_s
    @experiment = current_user.experiments.new(
      name: params.dig(:experiment, :name).to_s.strip,
      source: "collected",
      projects: Experiment.parse_projects(@projects_text),
      settings: settings_params
    )

    if @experiment.save
      ExperimentJob.perform_later(@experiment.id)
      redirect_to experiment_path(@experiment)
    else
      render :new, status: :unprocessable_entity
    end
  end

  def import_thesis
    experiment = Experiment.import_thesis!(current_user)
    ExperimentJob.perform_later(experiment.id)
    redirect_to experiment_path(experiment)
  end

  def show
    respond_to do |format|
      format.html do
        if @experiment.completed?
          @result = @experiment.result
          @hypotheses = Research::Hypotheses.new(@result).call
        end
      end
      format.json { render json: { status: @experiment.status, progress: @experiment.progress_percent } }
    end
  end

  def reanalyze
    return redirect_to experiment_path(@experiment), alert: "The experiment is still running." if @experiment.running?
    return redirect_to experiment_path(@experiment), alert: "No dataset to analyse." unless @experiment.dataset

    @experiment.assign_attributes(settings: settings_params, status: :pending, results: nil, error_message: nil)
    if @experiment.save
      ExperimentJob.perform_later(@experiment.id)
      redirect_to experiment_path(@experiment), notice: "Recomputing the experiment with the new settings."
    else
      redirect_to experiment_path(@experiment), alert: @experiment.errors.full_messages.first
    end
  end

  def repeat
    copy = current_user.experiments.create!(
      name: "#{@experiment.name.delete_suffix(' (frozen dataset)')} – rerun #{Time.current.strftime('%d %b %Y %H:%M')}",
      source: "collected", projects: @experiment.projects, settings: @experiment.settings
    )
    ExperimentJob.perform_later(copy.id)
    redirect_to experiment_path(copy), notice: "Collecting every repository again with the current analyser."
  end

  def download
    return redirect_to experiment_path(@experiment), alert: "Results are not ready yet." unless @experiment.completed?

    base = "#{@experiment.name.parameterize.presence || 'experiment'}-#{@experiment.id}"
    if params[:file] == "dataset"
      send_data JSON.pretty_generate(@experiment.dataset), type: "application/json", filename: "#{base}-dataset.json"
    else
      send_data results_zip, type: "application/zip", filename: "#{base}-results.zip"
    end
  end

  def destroy
    @experiment.destroy
    redirect_to experiments_path, notice: "Experiment deleted."
  end

  private

  def set_experiment
    @experiment = current_user.experiments.find_by(id: params[:id])
    redirect_to experiments_path, alert: "Experiment not found" unless @experiment
  end

  def settings_params
    raw = params.fetch(:experiment, {}).fetch(:settings, {}).permit(*Experiment::DEFAULT_SETTINGS.keys).to_h
    Experiment::DEFAULT_SETTINGS.merge(raw.transform_values { |v| v.to_s.strip }.compact_blank)
                                .transform_values { |v| v.to_s.match?(/\A\d+\z/) ? v.to_i : v }
  end

  def default_name(preset)
    preset == "thesis" ? "Thesis sample – rerun" : "Experiment #{Time.current.strftime('%d %b %Y')}"
  end

  def results_zip
    Dir.mktmpdir do |dir|
      Research::IqSensitivityReport.new(@experiment.result, dir).write
      File.write(File.join(dir, "dataset.json"), JSON.pretty_generate(@experiment.dataset))
      buffer = Zip::OutputStream.write_buffer do |zip|
        Dir.glob("**/*", base: dir).sort.each do |path|
          full = File.join(dir, path)
          next if File.directory?(full)
          zip.put_next_entry(path)
          zip.write(File.binread(full))
        end
      end
      buffer.string
    end
  end
end
