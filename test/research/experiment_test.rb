require "test_helper"

class ExperimentTest < ActiveSupport::TestCase
  def build(text, **attrs)
    Experiment.new(user: users(:one), name: "Sample", projects: Experiment.parse_projects(text), settings: Experiment::DEFAULT_SETTINGS, **attrs)
  end

  test "parses URL, ref and kind in any order" do
    parsed = Experiment.parse_projects("github.com/acme/one v1.0 application\n# comment\n\nhttps://github.com/acme/two.git library 3f2a1b")

    assert_equal [ "one", "https://github.com/acme/one", "v1.0", "application" ], parsed[0].values_at("name", "git", "ref", "kind")
    assert_equal [ "two", "3f2a1b", "library" ], parsed[1].values_at("name", "ref", "kind")
  end

  test "needs at least three distinct valid repositories" do
    assert_not build("https://github.com/acme/one\nhttps://github.com/acme/two").valid?
    assert_not build("https://github.com/acme/one\nhttps://github.com/acme/one\nhttps://github.com/acme/two").valid?
    assert_not build("https://gitlab.com/acme/one\nhttps://github.com/acme/two\nhttps://github.com/acme/three").valid?
    assert build("https://github.com/acme/one\nhttps://github.com/acme/two\nhttps://github.com/acme/three").valid?
  end

  test "rejects settings outside the allowed range" do
    experiment = build("https://github.com/a/one\nhttps://github.com/a/two\nhttps://github.com/a/three",
                       settings: Experiment::DEFAULT_SETTINGS.merge("samples" => 10))

    assert_not experiment.valid?
    assert_includes experiment.errors.full_messages.join, "samples"
  end

  test "the thesis manifest round-trips through the text format" do
    projects = Experiment.thesis_projects

    assert_equal projects, Experiment.parse_projects(Experiment.projects_text(projects))
  end
end
