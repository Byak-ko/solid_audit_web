require "test_helper"

class AnalyzersTest < ActiveSupport::TestCase
  test "security findings inside a nested class are reported once" do
    parsed = parse_ruby(<<~RUBY)
      class Outer
        def a; 1; end
        class Inner
          def run; eval("1"); end
        end
      end
    RUBY

    findings = parsed.flat_map { |c| SecurityAnalyzer.new(c).call }
    assert_equal [ "Outer::Inner" ], findings.map { |f| f[:class_name] }
  end

  test "a namespace class whose whole body is one nested class reports nothing itself" do
    parsed = parse_ruby(<<~RUBY)
      class Pry
        class CLI
          def run; eval("1"); end
        end
      end
    RUBY

    findings = parsed.flat_map { |c| SecurityAnalyzer.new(c).call }
    assert_equal [ "Pry::CLI" ], findings.map { |f| f[:class_name] }
  end

  test "hardcoded secrets ignore empty strings" do
    klass = parsed_class(<<~RUBY, "Conf")
      class Conf
        def a
          password = ""
          api_key = "sk-live-123"
        end
      end
    RUBY

    findings = SecurityAnalyzer.new(klass).call
    assert_equal 1, findings.size
    assert_match "api_key", findings.first[:description]
  end

  test "ISP severity uses the module size and the share of methods used" do
    parsed = parse_ruby(<<~RUBY)
      module Big
        #{(1..12).map { |i| "def m#{i}; end" }.join("\n")}
      end
      class User
        include Big
        def go; m1; end
      end
    RUBY
    map = parsed.index_by(&:name)
    user = map["User"]
    metrics = { loc: 10, cbo: 0, avg_cc: 1 }
    violation = Analyzers::IspAnalyzer.new(user, metrics, class_map: map).call.first

    assert_equal 12, violation[:module_methods]
    assert_in_delta 1 / 12.0, violation[:usage_ratio], 0.001
    assert_equal "critical", Debt::AdaptiveScorer.new(violation, metrics).call[:severity]
  end

  test "OCP type checks and case branches are scored separately" do
    base = { principle: "ocp", metrics: { loc: 10, cbo: 0, avg_cc: 1 } }

    type_checks = Debt::AdaptiveScorer.new(base.merge(ocp_branches: 0, type_check_count: 5), {}).call
    long_case   = Debt::AdaptiveScorer.new(base.merge(ocp_branches: 6, type_check_count: 0), {}).call

    assert_equal "medium", type_checks[:severity]
    assert_equal "high", long_case[:severity]
  end

  test "TDR uses 0.06 days per LOC and SQALE rating bands" do
    result = ->(debt) { Debt::DebtCalculator.new([ { metrics: { loc: 1000 }, debt_minutes: debt, violations: [] } ]).call }

    assert_in_delta 5.0, result.(1440)[:tdr_percent], 0.001
    assert_equal "A", result.(1440)[:rating]
    assert_equal "B", result.(1450)[:rating]
  end

  test "LSP accepts a splat override and flags an added required argument" do
    parsed = parse_ruby(<<~RUBY).index_by(&:name)
      class Base
        def initialize(client); end
        def call(a, b = 1); end
        def fetch(key); end
      end
      class Flexible < Base
        def call(*args); end
      end
      class Strict < Base
        def fetch(key, scope); end
      end
      class Configured < Base
        def initialize(client, retries); end
      end
    RUBY
    lsp = ->(name) { Analyzers::LspAnalyzer.new(parsed[name], {}, class_map: parsed).call }

    assert_empty lsp.("Flexible")
    assert_equal 1, lsp.("Strict").size
    assert_empty lsp.("Configured")
  end

  test "SQALE rating bands are shared by the debt calculator and the action plan" do
    assert_equal "A", Debt::DebtCalculator.rating_for(5.0)
    assert_equal "B", Debt::DebtCalculator.rating_for(5.004 + 0.002)
    assert_equal "E", Debt::DebtCalculator.rating_for(50.01)
  end
end
