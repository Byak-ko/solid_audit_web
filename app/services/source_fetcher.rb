class SourceFetcher
  class FetchError < StandardError; end

  EXCLUDED_DIRS = %w[/vendor/ /node_modules/ /test/ /spec/ /features/].freeze

  EXCLUDED_FILE_PATTERNS = [
    /_spec\.rb\z/,
    /_test\.rb\z/,
    /\Atest_/
  ].freeze

  def self.for(analysis)
    case analysis.source_kind
    when "zip"
      SourceFetcher::ZipStrategy.new(analysis)
    else
      SourceFetcher::GitStrategy.new(analysis.github_url, ref: analysis.git_ref)
    end
  end

  def initialize(*, **)
    @tmp_dir = nil
    @root = nil
  end

  def commit_sha
    nil
  end

  def root
    @root || @tmp_dir
  end

  def call
    acquire_source!
    candidates = Dir.glob("**/*.rb", base: root)
    files = self.class.filter_files(candidates).reject { |rel| File.symlink?(File.join(root, rel)) }
    Rails.logger.info "[SourceFetcher] Found #{candidates.size} .rb files, #{files.size} after excluding tests, vendored code and symlinks"
    raise FetchError, "No Ruby source files were found outside test and vendor directories" if files.empty?

    files.sort.map { |rel| File.join(root, rel) }
  end

  def relative_path(path)
    path.to_s.delete_prefix("#{root}/")
  end

  def cleanup
    if @tmp_dir && Dir.exist?(@tmp_dir)
      Rails.logger.info "[SourceFetcher] Cleaning up #{@tmp_dir}"
      FileUtils.rm_rf(@tmp_dir)
    end
  end

  def self.filter_files(relative_paths)
    relative_paths.reject do |path|
      excluded_dir?(path) || excluded_filename?(path)
    end
  end

  def self.excluded_dir?(path)
    anchored = "/#{path}"
    EXCLUDED_DIRS.any? { |dir| anchored.include?(dir) }
  end

  def self.excluded_filename?(path)
    basename = File.basename(path)
    EXCLUDED_FILE_PATTERNS.any? { |pat| basename.match?(pat) }
  end

  private

  def make_tmp_dir!(prefix = "solid_audit_")
    base = Rails.root.join("tmp", "analyses")
    FileUtils.mkdir_p(base)
    @tmp_dir = Dir.mktmpdir(prefix, base.to_s)
  end

  def acquire_source!
    raise NotImplementedError
  end
end
