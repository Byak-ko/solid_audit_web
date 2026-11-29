require "open3"

module Research
  # Runs every project of a manifest through the full analysis pipeline and freezes the results into a dataset: dataset.json is the input
  # of the experiment, the CSV files carry the same numbers for spreadsheets.
  class Collector
    DEFAULT_OWNER = "research@solidaudit.local".freeze
    FILE_FIELDS = %w[file_path loc wmc cbo lcom4 dit rfc mi halstead_bugs debt_minutes violations_count].freeze
    PROJECT_CSV_COLUMNS = %w[
      name kind source ref commit_sha analysis_id files loc violations debt_minutes tdr_percent rating
      security_critical security_high security_medium
      score_sqale score_ck score_mi score_security score_halstead uqi duration_s
    ].freeze

    def initialize(manifest_path: nil, out_dir: nil, owner_email: nil, owner: nil, only: nil, io: $stdout)
      @manifest_path = manifest_path
      @out_dir = out_dir && Pathname(out_dir)
      @owner_email = owner_email.presence || DEFAULT_OWNER
      @owner = owner
      @only = only.presence && only.split(",").map(&:strip)
      @io = io
    end

    def call
      projects = YAML.safe_load_file(@manifest_path).fetch("projects")
      projects = projects.select { |p| @only.include?(p["name"]) } if @only
      raise ArgumentError, "No projects selected from #{@manifest_path}" if projects.empty?

      entries = projects.each_with_index.filter_map do |project, i|
        @io.puts "[#{i + 1}/#{projects.size}] #{project['name']} …"
        collect_project(project)
      end

      dataset = merge_with_existing(entries)
      write(dataset)
      @io.puts "Dataset: #{dataset['projects'].size} projects → #{@out_dir.join('dataset.json')}"
      dataset
    end

    attr_reader :last_error

    def collect_project(project)
      @last_error = nil
      collect(project)
    end

    def build_dataset(entries, manifest: nil)
      {
        "experiment" => "iq_sensitivity",
        "created_at" => Time.now.utc.iso8601,
        "analyzer_version" => analyzer_version,
        "weights" => Quality::UnifiedQualityScore::WEIGHTS.transform_keys(&:to_s),
        "manifest" => manifest,
        "projects" => entries
      }
    end

    private

    def owner
      @owner ||= User.find_or_create_by!(email: @owner_email) do |u|
        u.password = SecureRandom.base58(24)
      end
    end

    def collect(project)
      analysis = build_analysis(project)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      analysis.update!(status: :running, current_step: "cloning", files_processed: 0)
      AnalysisRunner.new(analysis).call
      analysis.update!(status: :completed, current_step: nil, current_file: nil)
      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      entry = export(project, analysis.reload, duration)
      @io.puts "      #{entry['files']} files, IQ=#{entry['uqi']}, #{duration.round(1)} s, commit #{entry['commit_sha']&.first(10)}"
      entry
    rescue StandardError => e
      analysis&.update_columns(status: Analysis.statuses[:failed], error_message: e.message)
      @last_error = e.message
      @io.puts "      FAILED: #{e.class}: #{e.message}"
      nil
    end

    def build_analysis(project)
      if project["zip"]
        stored = "#{SecureRandom.uuid}.zip"
        FileUtils.mkdir_p(SourceFetcher::ZipStrategy.upload_dir)
        FileUtils.cp(project["zip"], SourceFetcher::ZipStrategy.upload_path(stored))
        Analysis.create!(user: owner, source_kind: "zip", upload_filename: stored,
                         project_name: project["name"], status: :pending)
      else
        Analysis.create!(user: owner, source_kind: "git", github_url: project.fetch("git"),
                         git_ref: project["ref"], project_name: project["name"], status: :pending)
      end
    end

    def export(project, analysis, duration)
      reports = analysis.file_reports.order(:file_path)
      severities = analysis.security_findings.group(:severity).count
      scores = Quality::UnifiedQualityScore.component_scores(analysis)

      {
        "name" => project["name"],
        "kind" => project["kind"],
        "source" => project["git"] || project["zip"],
        "ref" => project["ref"],
        "commit_sha" => analysis.commit_sha,
        "analysis_id" => analysis.id,
        "files" => reports.size,
        "loc" => reports.sum(:loc),
        "violations" => analysis.total_violations,
        "debt_minutes" => analysis.total_debt_minutes,
        "tdr_percent" => analysis.tdr_percent,
        "rating" => analysis.rating,
        "security_counts" => %w[critical high medium].to_h { |s| [ s, severities[s].to_i ] },
        "scores" => scores.transform_keys(&:to_s),
        "uqi" => analysis.unified_quality_score,
        "duration_s" => duration.round(2),
        "analyzed_at" => analysis.updated_at.utc.iso8601,
        "file_reports" => reports.pluck(*FILE_FIELDS).map { |row| FILE_FIELDS.zip(row).to_h }
      }
    end

    # Re-collecting a subset (ONLY=...) replaces just those projects.
    def merge_with_existing(entries)
      path = @out_dir.join("dataset.json")
      previous = @only && path.exist? ? JSON.parse(path.read).fetch("projects", []) : []
      fresh = entries.map { |e| e["name"] }
      projects = previous.reject { |p| fresh.include?(p["name"]) } + entries

      build_dataset(projects, manifest: @manifest_path.to_s.delete_prefix("#{Rails.root}/"))
    end

    def analyzer_version
      sha, = Open3.capture2("git", "-C", Rails.root.to_s, "rev-parse", "--short", "HEAD")
      dirty, = Open3.capture2("git", "-C", Rails.root.to_s, "status", "--porcelain", "--", "app", "lib")
      "#{sha.strip}#{'+uncommitted' unless dirty.strip.empty?}"
    end

    def write(dataset)
      FileUtils.mkdir_p(@out_dir.join("files"))
      @out_dir.join("dataset.json").write(JSON.pretty_generate(dataset))

      rows = dataset["projects"].map do |p|
        [ p["name"], p["kind"], p["source"], p["ref"], p["commit_sha"], p["analysis_id"], p["files"], p["loc"],
          p["violations"], p["debt_minutes"], p["tdr_percent"], p["rating"],
          *p["security_counts"].values_at("critical", "high", "medium"),
          *p["scores"].values_at("sqale", "ck", "mi", "security", "halstead"), p["uqi"], p["duration_s"] ]
      end
      @out_dir.join("projects.csv").write(SimpleCsv.dump(PROJECT_CSV_COLUMNS, rows))

      dataset["projects"].each do |p|
        file_rows = p["file_reports"].map { |f| f.values_at(*FILE_FIELDS) }
        @out_dir.join("files", "#{p['name']}.csv").write(SimpleCsv.dump(FILE_FIELDS, file_rows))
      end
    end
  end
end
