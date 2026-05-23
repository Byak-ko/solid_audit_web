module Analyzers
  class DipAnalyzer
    # Core Ruby / stdlib classes whose instantiation is normal, not a DI smell.
    STDLIB_CLASSES = %w[
      String Integer Float Symbol Array Hash Set Struct OpenStruct
      Range Regexp Proc Method UnboundMethod
      IO File Dir Tempfile StringIO
      Thread Fiber Mutex ConditionVariable Monitor
      Time Date DateTime
      StandardError RuntimeError ArgumentError TypeError NameError
      NotImplementedError StopIteration IndexError KeyError RangeError
      IOError Errno::ENOENT Errno::EACCES SystemCallError
      Logger Encoding
    ].to_set.freeze

    # Minimum number of instantiations before we report a violation.
    INSTANTIATION_THRESHOLD = 2

    def initialize(parsed_class, metrics)
      @parsed_class = parsed_class
      @metrics = metrics
    end

    def call
      instantiations = []

      @parsed_class.methods.each do |method|
        collect_direct_instantiations(method.node, instantiations)
      end

      uniq = instantiations.uniq
      return [] if uniq.size < INSTANTIATION_THRESHOLD

      [
        build_violation(
          "#{uniq.size} direct instantiation(s) (#{uniq.join(', ')}.new) — use dependency injection instead",
          uniq.size
        )
      ]
    end

    private

    def collect_direct_instantiations(root, results)
      AstBoundedWalk.each_node(root) do |node|
        next unless node.type == :send && node.children[1] == :new
        next unless node.children[0].is_a?(AST::Node) && node.children[0].type == :const

        name = const_name(node.children[0])
        results << name if name && !injectable?(name)
      end
    end

    def injectable?(name)
      # Stdlib/core classes are never a DI concern.
      return true if STDLIB_CLASSES.include?(name.split("::").last)
      # Gem utilities (e.g. Gem::Version)
      return true if name.start_with?("Gem::", "RSpec::", "ActiveSupport::")
      # Self-referential: MyClass.new inside MyClass
      name == @parsed_class.name || name.start_with?("#{@parsed_class.name}::")
    end

    def const_name(node)
      return nil unless node.is_a?(AST::Node) && node.type == :const

      parent = const_name(node.children[0])
      name = node.children[1].to_s
      parent ? "#{parent}::#{name}" : name
    end

    def build_violation(description, count)
      {
        principle: "dip",
        class_name: @parsed_class.name,
        description: description,
        direct_instantiations: count,
        metrics: @metrics
      }
    end
  end
end
