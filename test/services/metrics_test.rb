require "test_helper"

class MetricsTest < ActiveSupport::TestCase
  test "WMC sums McCabe complexity of public methods; case adds one per when" do
    klass = parsed_class(<<~RUBY, "Calc")
      class Calc
        def run(x)
          if x > 0 && x < 10
            :a
          end
          case x
          when 1 then :b
          when 2 then :c
          end
        end

        def other; 1; end

        private

        def hidden(x); x ? 1 : 2; end
      end
    RUBY

    stats = Metrics::WmcMetric.new(klass).stats
    assert_equal 6, stats[:wmc]            # run: 1 + if + && + 2 whens = 5; other: 1
    assert_in_delta 3.0, stats[:avg_cc]
  end

  test "each rescue clause is a decision point" do
    klass = parsed_class(<<~RUBY, "Safe")
      class Safe
        def call
          work
        rescue ArgumentError
          1
        rescue TypeError
          2
        end
      end
    RUBY

    assert_equal 3, Metrics::WmcMetric.new(klass).stats[:wmc]
  end

  test "DIT counts each ancestor once and resolves names lexically" do
    parsed = parse_ruby(<<~RUBY)
      class Model < ApplicationRecord; def a; end; end
      class Child < Model; def b; end; end
      class Adapter < SomeGem::Base; def c; end; end
      class Plain; def d; end; end
      module Admin
        class Base < ApplicationRecord; def e; end; end
        class Users < Base; def f; end; end
      end
    RUBY
    map = parsed.index_by(&:name)
    dit = ->(name) { Metrics::DitMetric.new(map.fetch(name), class_map: map).call }

    assert_equal 1, dit.("Model")
    assert_equal 2, dit.("Child")
    assert_equal 1, dit.("Adapter")
    assert_equal 0, dit.("Plain")
    assert_equal 2, dit.("Admin::Users")
  end

  test "LCOM4 counts method groups connected through shared instance variables" do
    klass = parsed_class(<<~RUBY, "L")
      class L
        def a; @x; end
        def b; @x + @y; end
        def c; @z; end
      end
    RUBY

    assert_equal 2, Metrics::Lcom4Metric.new(klass).call
  end

  test "Halstead volume, difficulty and effort follow the textbook formulas" do
    klass = parsed_class(<<~RUBY, "H")
      class H
        def f; 1 + 2; end
      end
    RUBY

    h = Metrics::HalsteadMetric.new(klass).call
    assert_equal [ 1, 2, 1, 2 ], h.values_at(:n1, :n2, :N1, :N2)
    assert_in_delta 3 * Math.log2(3), h[:volume], 0.01
    assert_in_delta 0.5, h[:difficulty], 0.001
    assert_in_delta 0.5 * 3 * Math.log2(3), h[:effort], 0.01
  end

  test "outer class metrics do not include nested class bodies" do
    parsed = parse_ruby(<<~RUBY)
      class Outer
        def a; 1 + 2; end
        class Inner
          def b; Dep.new; 3 * 4; end
        end
      end
    RUBY
    outer = parsed.find { |c| c.name == "Outer" }

    assert_equal 1, Metrics::HalsteadMetric.new(outer).call[:N1]
    assert_equal 0, Metrics::CboMetric.new(outer).call
  end

  test "Maintainability Index matches the normalised SEI formula" do
    # 171 - 5.2 ln(1000) - 0.23 * 2 - 16.2 ln(100) = 60.016 -> * 100 / 171
    assert_in_delta 35.1, Metrics::MaintainabilityIndexMetric.call(volume: 1000, avg_cc: 2, loc: 100), 0.01
  end

  test "MI bands are the SEI 85/65 thresholds rescaled to 0..100" do
    assert_equal :high,   Metrics::MaintainabilityIndexMetric.band(50)
    assert_equal :medium, Metrics::MaintainabilityIndexMetric.band(40)
    assert_equal :low,    Metrics::MaintainabilityIndexMetric.band(30)
  end

  test "LOC skips blank lines, comments, =begin blocks and the __END__ section" do
    lines = <<~RUBY.lines
      # comment
      class A

        def a; end
      =begin
      def hidden; end
      =end
      end
      __END__
      data line
    RUBY

    assert_equal 3, Metrics::LocMetric.count(lines)
  end

  test "LOC tolerates bytes that are not valid UTF-8" do
    assert_equal 1, Metrics::LocMetric.count([ "# caf\xE9\n", "x = \"\xFF\"\n" ])
  end

  test "MOOD coupling factor counts client relations between analysed classes only" do
    parsed = parse_ruby(<<~RUBY)
      class Base; def a; end; end
      class Repo < Base
        def find; Mapper.new; Logger.new; end
      end
      class Mapper
        def map; Repo.new; end
      end
    RUBY

    assert_in_delta 2 / 6.0, Quality::MoodCalculator.new(parsed).call.cof, 0.001
  end
end
