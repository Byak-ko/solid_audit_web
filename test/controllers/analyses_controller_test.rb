require "test_helper"

class AnalysesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @analysis = Analysis.create!(
      user: users(:one), source_kind: "git", github_url: "https://github.com/acme/app",
      project_name: "acme/app", status: :completed
    )
    @analysis.file_reports.create!(file_path: "app/models/user.rb", loc: 40, wmc: 5, mi: 55.5)
  end

  test "owner can open the report" do
    sign_in users(:one)
    get analysis_path(@analysis)
    assert_response :success
  end

  test "the report explains the security score and lists violations without inline scripts" do
    report = @analysis.file_reports.first
    report.security_findings.create!(kind: "dangerous_method", severity: :critical, line: 3, description: "eval")
    report.violations.create!(principle: "srp", severity: :high, class_name: "User", description: "too big",
                              remediation_minutes: 90)
    @analysis.update!(security_score: 90, security_rating: "S:A")
    sign_in users(:one)

    get analysis_path(@analysis)

    assert_response :success
    assert_select ".security-summary__formula", text: /1×10\s*=\s*90/
    assert_select ".violation-description", text: "too big"
    assert_select "[onclick]", count: 0
  end

  test "another user cannot open someone else's report" do
    sign_in users(:two)
    get analysis_path(@analysis)
    assert_redirected_to root_path
  end

  test "guests cannot open reports that belong to a user" do
    get analysis_path(@analysis)
    assert_redirected_to root_path
  end

  test "owner gets the printable report with every section in one page" do
    sign_in users(:one)
    get report_analysis_path(@analysis)

    assert_response :success
    assert_select "section.report-section h2", minimum: 5
    assert_select "nav.tabs-nav", count: 0
  end

  test "another user cannot open someone else's printable report" do
    sign_in users(:two)
    get report_analysis_path(@analysis)
    assert_redirected_to root_path
  end

  test "the status endpoint reports progress for polling clients" do
    sign_in users(:one)
    get analysis_path(@analysis, format: :json)

    assert_response :success
    assert_equal "completed", response.parsed_body["status"]
  end

  test "file metrics export as CSV" do
    sign_in users(:one)
    get analysis_path(@analysis, format: :csv)

    assert_response :success
    lines = response.body.lines.map(&:chomp)
    assert_equal FileMetricsCsv::COLUMNS.join(","), lines.first
    assert lines.second.start_with?("app/models/user.rb,40,5,")
  end

  test "a repository address is normalised before the analysis is queued" do
    sign_in users(:one)

    assert_difference -> { Analysis.count }, 1 do
      post analyses_path, params: { source_kind: "git", github_url: "github.com/rails/rails.git" }
    end

    analysis = Analysis.order(:id).last
    assert_equal "https://github.com/rails/rails", analysis.github_url
    assert_equal "rails/rails", analysis.project_name
    assert_redirected_to analysis_path(analysis)
  end

  test "an address that is not a GitHub repository is rejected up front" do
    assert_no_difference -> { Analysis.count } do
      post analyses_path, params: { source_kind: "git", github_url: "https://example.com/some/repo" }
    end

    assert_redirected_to root_path
    assert_match "GitHub repository URL", flash[:alert]
  end

  test "guests keep access to the runs they started" do
    post analyses_path, params: { source_kind: "git", github_url: "https://github.com/acme/tool" }
    analysis = Analysis.order(:id).last

    get analysis_path(analysis)
    assert_response :success
  end
end
