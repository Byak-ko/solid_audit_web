class SourceFetcher
  class GitStrategy < SourceFetcher
    GITHUB_URL_PATTERN = %r{\Ahttps://github\.com/[\w.\-]+/[\w.\-]+\z}
    REF_PATTERN = %r{\A[\w.][\w.\-/]*\z}

    attr_reader :commit_sha

    def self.normalize_url(input)
      path = input.to_s.strip
                  .sub(/\Agit@github\.com:/i, "github.com/")
                  .sub(%r{\Ahttps?://}i, "")
                  .sub(/\Awww\./i, "")
                  .sub(/[?#].*\z/m, "")
      host, owner, repo = path.split("/", 4)
      return "https://#{path.delete_suffix('/')}" unless host&.casecmp?("github.com") && owner.present? && repo.present?

      "https://github.com/#{owner}/#{repo.delete_suffix('.git')}"
    end

    def self.valid_url?(url)
      url.to_s.match?(GITHUB_URL_PATTERN)
    end

    def initialize(github_url, ref: nil)
      super
      @github_url = self.class.normalize_url(github_url)
      @ref = ref.presence
    end

    private

    def acquire_source!
      validate_url!
      @ref ? fetch_ref : clone_repo
    end

    def validate_url!
      raise FetchError, "Invalid GitHub URL: #{@github_url}" unless self.class.valid_url?(@github_url)
      raise FetchError, "Invalid git ref: #{@ref}" if @ref && !@ref.match?(REF_PATTERN)
    end

    def clone_repo
      make_tmp_dir!
      @root = File.join(@tmp_dir, "repo")
      Rails.logger.info "[SourceFetcher::GitStrategy] Cloning #{@github_url} into #{@root}"
      repo = Git.clone("#{@github_url}.git", "repo", path: @tmp_dir, depth: 1)
      @commit_sha = repo.object("HEAD").sha
      Rails.logger.info "[SourceFetcher::GitStrategy] Clone complete at #{@commit_sha}"
    rescue Git::Error => e
      fail_fetch!(e, "Could not download #{@github_url}")
    end

    def fetch_ref
      make_tmp_dir!
      @root = File.join(@tmp_dir, "repo")
      Rails.logger.info "[SourceFetcher::GitStrategy] Fetching #{@github_url} @ #{@ref} into #{@root}"
      repo = Git.init(@root)
      repo.add_remote("origin", "#{@github_url}.git")
      repo.fetch("origin", ref: @ref, depth: 1)
      repo.checkout("FETCH_HEAD")
      @commit_sha = repo.object("HEAD").sha
      Rails.logger.info "[SourceFetcher::GitStrategy] Checked out #{@commit_sha}"
    rescue Git::Error => e
      fail_fetch!(e, "Could not fetch #{@ref} from #{@github_url}")
    end

    def fail_fetch!(error, summary)
      Rails.logger.error "[SourceFetcher::GitStrategy] #{summary}: #{error.message}"
      cleanup
      raise FetchError, user_message(error, summary)
    end

    def user_message(error, summary)
      stderr = error.respond_to?(:result) ? error.result.stderr.to_s : ""
      if stderr.match?(/could not read Username|terminal prompts disabled|Repository not found|Authentication failed/i)
        return "Repository #{@github_url} was not found or is private. Only public GitHub repositories can be analysed."
      end

      detail = stderr.lines.map(&:strip).reject(&:empty?).last.to_s.delete_prefix("fatal: ")
      detail.empty? ? "#{summary}." : "#{summary}: #{detail}"
    end
  end
end
