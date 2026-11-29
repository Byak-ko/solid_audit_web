require "test_helper"
require "zip"

class SourceFetcherTest < ActiveSupport::TestCase
  setup do
    @fetchers = []
  end

  teardown do
    @fetchers.each(&:cleanup)
  end

  test "GitHub URLs are normalised to https://github.com/owner/repo" do
    normalize = ->(url) { SourceFetcher::GitStrategy.normalize_url(url) }

    assert_equal "https://github.com/acme/app", normalize.("  github.com/acme/app  ")
    assert_equal "https://github.com/acme/app", normalize.("http://www.github.com/acme/app.git/")
    assert_equal "https://github.com/acme/app", normalize.("https://github.com/acme/app/tree/main/lib?tab=readme")
    assert_equal "https://github.com/acme/app", normalize.("git@github.com:acme/app.git")
  end

  test "only GitHub repository URLs are accepted" do
    assert SourceFetcher::GitStrategy.valid_url?("https://github.com/acme/app")
    refute SourceFetcher::GitStrategy.valid_url?("https://gitlab.com/acme/app")
    refute SourceFetcher::GitStrategy.valid_url?("https://github.com/acme")
    refute SourceFetcher::GitStrategy.valid_url?("file:///etc/passwd")
  end

  test "a ZIP with one top folder is analysed from inside it, without tests or non-Ruby files" do
    fetcher = zip_fetcher(
      "proj/app/models/user.rb" => "class User; end",
      "proj/test/models/user_test.rb" => "class UserTest; end",
      "proj/README.md" => "# readme",
      "__MACOSX/proj/app/models/._user.rb" => "binary"
    )

    files = fetcher.call

    assert_equal [ "app/models/user.rb" ], files.map { |f| fetcher.relative_path(f) }
    refute File.exist?(File.join(fetcher.root, "README.md"))
  end

  test "a ZIP without a top folder keeps its own paths" do
    fetcher = zip_fetcher("app/a.rb" => "class A; end", "lib/b.rb" => "class B; end")

    assert_equal [ "app/a.rb", "lib/b.rb" ], fetcher.call.map { |f| fetcher.relative_path(f) }
  end

  test "an entry escaping the extraction directory aborts the analysis" do
    fetcher = zip_fetcher("../evil.rb" => "class Evil; end")

    assert_raises(SourceFetcher::FetchError) { fetcher.call }
  end

  test "an archive without Ruby sources fails with a clear message" do
    fetcher = zip_fetcher("docs/readme.md" => "nothing to see")

    error = assert_raises(SourceFetcher::FetchError) { fetcher.call }
    assert_match "No Ruby source files", error.message
  end

  private

  def zip_fetcher(entries)
    stored = "#{SecureRandom.uuid}.zip"
    FileUtils.mkdir_p(SourceFetcher::ZipStrategy.upload_dir)
    Zip::OutputStream.open(SourceFetcher::ZipStrategy.upload_path(stored).to_s) do |zip|
      entries.each do |name, content|
        zip.put_next_entry(name)
        zip.write(content)
      end
    end

    analysis = Analysis.new(source_kind: "zip", upload_filename: stored, project_name: "proj")
    SourceFetcher.for(analysis).tap { |fetcher| @fetchers << fetcher }
  end
end
