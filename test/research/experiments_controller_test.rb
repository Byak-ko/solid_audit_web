require "test_helper"

class ExperimentsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveJob::TestHelper

  test "research pages require sign in" do
    get experiments_path
    assert_redirected_to new_user_session_path
  end

  test "starting an experiment validates the repositories and queues the job" do
    sign_in users(:one)

    post experiments_path, params: { experiment: { name: "Too small", projects_text: "https://github.com/acme/one" } }
    assert_response :unprocessable_entity

    assert_enqueued_with(job: ExperimentJob) do
      post experiments_path, params: { experiment: { name: "Three", projects_text: "https://github.com/a/one\nhttps://github.com/a/two\nhttps://github.com/a/three",
                                                     settings: { seed: "7", samples: "500" } } }
    end
    experiment = Experiment.last
    assert_redirected_to experiment_path(experiment)
    assert_equal 7, experiment.setting(:seed)
    assert_equal 500, experiment.setting(:samples)
  end

  test "the thesis dataset opens as a full report with downloads" do
    sign_in users(:one)
    perform_enqueued_jobs { post import_thesis_experiments_path }
    experiment = users(:one).experiments.last

    assert experiment.completed?
    get experiment_path(experiment)
    assert_response :success
    assert_select ".exp-hypothesis", 6
    assert_select "[data-chart-type-value='spec']", minimum: 5

    get download_experiment_path(experiment)
    assert_equal "application/zip", response.media_type
    get download_experiment_path(experiment, file: "dataset")
    assert_equal 16, JSON.parse(response.body)["projects"].size
  end

  test "another user cannot open someone else's experiment" do
    experiment = users(:one).experiments.create!(name: "Mine", projects: Experiment.thesis_projects.first(3), settings: Experiment::DEFAULT_SETTINGS)
    sign_in users(:two)

    get experiment_path(experiment)
    assert_redirected_to experiments_path
  end
end
