class Experiment < ApplicationRecord
  belongs_to :user

  attr_accessor :projects_text

  enum :status, { pending: 0, collecting: 1, analyzing: 2, completed: 3, failed: 4 }

  SOURCES = %w[collected imported].freeze
  KINDS = %w[library application].freeze
  MIN_PROJECTS = 3
  MAX_PROJECTS = 40
  DEFAULT_SETTINGS = { "seed" => 20_260_930, "samples" => 10_000, "kappa" => 50, "bootstrap" => 2_000 }.freeze
  SETTING_LIMITS = {
    "seed" => 1..2_147_483_647,
    "samples" => 100..50_000,
    "kappa" => 1..1_000,
    "bootstrap" => 100..10_000
  }.freeze
  THESIS_MANIFEST = Rails.root.join("research", "iq_sensitivity", "projects.yml")
  THESIS_DATASET = Rails.root.join("research", "iq_sensitivity", "data", "dataset.json")

  validates :name, presence: true, length: { maximum: 120 }
  validates :source, inclusion: { in: SOURCES }
  validate :projects_are_valid
  validate :settings_are_valid

  def self.parse_projects(text)
    text.to_s.lines.map(&:strip).reject { |l| l.empty? || l.start_with?("#") }.map do |line|
      tokens = line.split(/[\s,;]+/)
      url = SourceFetcher::GitStrategy.normalize_url(tokens.find { |t| t.match?(/github\.com/i) } || tokens.first)
      rest = tokens.reject { |t| t.match?(/github\.com/i) }
      kind = rest.find { |t| KINDS.include?(t.downcase) }&.downcase
      ref = (rest - [ kind ].compact).first
      { "name" => url.to_s.split("/").last.to_s.delete_suffix(".git"), "git" => url, "ref" => ref.presence, "kind" => kind || "library" }
    end
  end

  def self.projects_text(projects)
    projects.map { |p| [ p["git"], p["ref"], p["kind"] ].compact.join(" ") }.join("\n")
  end

  def self.thesis_projects
    YAML.safe_load_file(THESIS_MANIFEST).fetch("projects").filter_map do |p|
      next unless p["git"]
      { "name" => p["name"], "git" => p["git"], "ref" => p["ref"]&.to_s, "kind" => p["kind"] || "library" }
    end
  end

  def self.import_thesis!(user)
    dataset = JSON.parse(THESIS_DATASET.read)
    create!(
      user: user, name: "Thesis sample (frozen dataset)", source: "imported", status: :pending,
      settings: DEFAULT_SETTINGS.dup, dataset: dataset, projects_done: dataset["projects"].size,
      projects: dataset["projects"].map { |p| { "name" => p["name"], "git" => p["source"], "ref" => p["ref"], "kind" => p["kind"] } }
    )
  end

  def setting(key)
    (settings || {}).fetch(key.to_s, DEFAULT_SETTINGS[key.to_s]).to_i
  end

  def running?
    pending? || collecting? || analyzing?
  end

  def finished?
    completed? || failed?
  end

  def progress_percent
    return 100 if finished?
    return 95 if analyzing?
    return 0 if projects.empty?
    (projects_done.to_f / projects.size * 90).round
  end

  def project_state(index)
    name = projects[index]["name"]
    return :failed if failures.any? { |f| f["name"] == name }
    return :done if index < projects_done
    return :current if collecting? && index == projects_done
    :waiting
  end

  def result
    @result ||= results&.deep_symbolize_keys
  end

  def dataset_projects
    dataset ? dataset.fetch("projects", []) : []
  end

  def total_files
    dataset_projects.sum { |p| p["files"].to_i }
  end

  def total_loc
    dataset_projects.sum { |p| p["loc"].to_i }
  end

  def analysis_ids
    dataset_projects.to_h { |p| [ p["name"], p["analysis_id"] ] }
  end

  def duration_seconds
    return unless started_at
    ((finished_at || Time.current) - started_at).round
  end

  private

  def projects_are_valid
    list = Array(projects)
    if list.size < MIN_PROJECTS || list.size > MAX_PROJECTS
      errors.add(:projects, "must list between #{MIN_PROJECTS} and #{MAX_PROJECTS} repositories")
    end
    invalid = list.reject { |p| SourceFetcher::GitStrategy.valid_url?(p["git"]) }
    errors.add(:projects, "contain an invalid GitHub URL: #{invalid.first['git'].presence || '(empty)'}") if invalid.any?
    bad_ref = list.find { |p| p["ref"].present? && !p["ref"].match?(SourceFetcher::GitStrategy::REF_PATTERN) }
    errors.add(:projects, "contain an invalid tag, branch or commit: #{bad_ref['ref']}") if bad_ref
    names = list.map { |p| p["name"] }
    duplicate = names.find { |n| names.count(n) > 1 }
    errors.add(:projects, "contain the repository #{duplicate} twice") if duplicate
  end

  def settings_are_valid
    SETTING_LIMITS.each do |key, range|
      value = (settings || {})[key]
      next if value.nil?
      errors.add(:settings, "#{key} must be between #{range.min} and #{range.max}") unless value.to_s.match?(/\A\d+\z/) && range.cover?(value.to_i)
    end
  end
end
