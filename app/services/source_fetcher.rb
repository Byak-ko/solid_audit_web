class SourceFetcher
  class FetchError < StandardError; end

  GITHUB_URL_PATTERN = %r{\Ahttps://github\.com/[\w.\-]+/[\w.\-]+\z}

  EXCLUDED_DIRS = %w[/vendor/ /node_modules/ /test/ /spec/ /features/].freeze

  EXCLUDED_FILE_PATTERNS = [
    /_spec\.rb\z/,
    /_test\.rb\z/,
    /\Atest_/
  ].freeze

  def initialize(github_url)
    @github_url = github_url.chomp("/").sub(/\.git\z/, "")
  end

  def call
    validate_url!
    clone_repo
    all_rb = Dir.glob(File.join(@tmp_dir, "**", "*.rb"))
    files = filter_files(all_rb)
    Rails.logger.info "[SourceFetcher] Found #{all_rb.size} total .rb files, #{files.size} after filtering (excluded #{all_rb.size - files.size} test/vendor files)"
    files
  end

  def cleanup
    if @tmp_dir && Dir.exist?(@tmp_dir)
      Rails.logger.info "[SourceFetcher] Cleaning up #{@tmp_dir}"
      FileUtils.rm_rf(@tmp_dir)
    end
  end

  def repo_path
    @tmp_dir
  end

  private

  def validate_url!
    unless @github_url.match?(GITHUB_URL_PATTERN)
      raise FetchError, "Invalid GitHub URL: #{@github_url}"
    end
  end

  def clone_repo
    base = Rails.root.join("tmp", "analyses")
    FileUtils.mkdir_p(base)
    @tmp_dir = Dir.mktmpdir("solid_audit_", base.to_s)
    Rails.logger.info "[SourceFetcher] Cloning #{@github_url} into #{@tmp_dir}"
    Git.clone("#{@github_url}.git", "", path: @tmp_dir, depth: 1)
    Rails.logger.info "[SourceFetcher] Clone complete"
  rescue Git::Error => e
    Rails.logger.error "[SourceFetcher] Git clone failed: #{e.message}"
    cleanup
    raise FetchError, "Failed to clone repository: #{e.message}"
  end

  def filter_files(files)
    files.reject do |f|
      excluded_dir?(f) || excluded_filename?(f)
    end
  end

  def excluded_dir?(path)
    EXCLUDED_DIRS.any? { |dir| path.include?(dir) }
  end

  def excluded_filename?(path)
    basename = File.basename(path)
    EXCLUDED_FILE_PATTERNS.any? { |pat| basename.match?(pat) }
  end
end
