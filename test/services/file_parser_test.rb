require "test_helper"

class FileParserTest < ActiveSupport::TestCase
  test "bare private switches visibility for the methods below it" do
    klass = parsed_class(<<~RUBY, "Foo")
      class Foo
        def a; end
        private
        def b; end
      end
    RUBY

    assert_equal({ a: :public, b: :private }, klass.methods.to_h { |m| [ m.name, m.visibility ] })
  end

  test "private with a symbol affects only that method" do
    klass = parsed_class(<<~RUBY, "Foo")
      class Foo
        def a; end
        private :a
        def b; end
      end
    RUBY

    assert_equal({ a: :private, b: :public }, klass.methods.to_h { |m| [ m.name, m.visibility ] })
  end

  test "private def is recorded and does not change the default" do
    klass = parsed_class(<<~RUBY, "Foo")
      class Foo
        private def helper; end
        def b; end
      end
    RUBY

    assert_equal({ helper: :private, b: :public }, klass.methods.to_h { |m| [ m.name, m.visibility ] })
  end

  test "nested classes are separate and their ivars do not leak outward" do
    parsed = parse_ruby(<<~RUBY)
      class Outer
        def a; @x; end
        class Inner
          def b; @y; end
        end
      end
    RUBY

    assert_equal %w[Outer Outer::Inner], parsed.map(&:name)
    assert_equal [ :@x ], parsed.first.instance_variables
  end

  test "a lone private def as the whole body is still recorded" do
    klass = parsed_class(<<~RUBY, "Foo")
      class Foo
        private def helper; end
      end
    RUBY

    assert_equal({ helper: :private }, klass.methods.to_h { |m| [ m.name, m.visibility ] })
  end

  test "class lines exclude nested classes so their code is counted once" do
    parsed = parse_ruby(<<~RUBY).index_by(&:name)
      class Outer
        def a
          1
        end

        class Inner
          def b
            2
          end
        end
      end
    RUBY

    assert_equal 5, Metrics::LocMetric.new(parsed["Outer"]).call
    assert_equal 5, Metrics::LocMetric.new(parsed["Outer::Inner"]).call
  end

  test "namespace modules without methods are not reported" do
    names = parse_ruby(<<~RUBY).map(&:name)
      module Api
        class Client
          def get; end
        end
      end
    RUBY

    assert_equal [ "Api::Client" ], names
  end
end
