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
      SourceFetcher::GitStrategy.new(analysis.github_url)
    end
  end

  def initialize(*)
    @tmp_dir = nil
  end

  def call
    acquire_source!
    all_rb = Dir.glob(File.join(@tmp_dir, "**", "*.rb"))
    files = self.class.filter_files(all_rb)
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

  def self.filter_files(files)
    files.reject do |f|
      excluded_dir?(f) || excluded_filename?(f)
    end
  end

  def self.excluded_dir?(path)
    EXCLUDED_DIRS.any? { |dir| path.include?(dir) }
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
