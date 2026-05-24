class SourceFetcher
  class GitStrategy < SourceFetcher
    GITHUB_URL_PATTERN = %r{\Ahttps://github\.com/[\w.\-]+/[\w.\-]+\z}

    def initialize(github_url)
      super
      @github_url = github_url.to_s.chomp("/").sub(/\.git\z/, "")
    end

    private

    def acquire_source!
      validate_url!
      clone_repo
    end

    def validate_url!
      unless @github_url.match?(GITHUB_URL_PATTERN)
        raise FetchError, "Invalid GitHub URL: #{@github_url}"
      end
    end

    def clone_repo
      make_tmp_dir!
      Rails.logger.info "[SourceFetcher::GitStrategy] Cloning #{@github_url} into #{@tmp_dir}"
      Git.clone("#{@github_url}.git", "", path: @tmp_dir, depth: 1)
      Rails.logger.info "[SourceFetcher::GitStrategy] Clone complete"
    rescue Git::Error => e
      Rails.logger.error "[SourceFetcher::GitStrategy] Git clone failed: #{e.message}"
      cleanup
      raise FetchError, "Failed to clone repository: #{e.message}"
    end
  end
end
