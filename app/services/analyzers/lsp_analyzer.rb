module Analyzers
  class LspAnalyzer
    def initialize(parsed_class, metrics, class_map: {})
      @parsed_class = parsed_class
      @metrics = metrics
      @class_map = class_map
    end

    def call
      return [] unless @parsed_class.superclass

      violations = []

      @parsed_class.methods.each do |method|
        if raises_not_implemented?(method.node)
          violations << build_violation(
            "Method '#{method.name}' raises NotImplementedError — subclass can't substitute parent"
          )
        end

        next if method.name == :initialize

        parent_method = find_parent_method(method.name)
        if parent_method && narrows_arguments?(parent_method, method)
          violations << build_violation(
            "Method '#{method.name}' narrows argument list compared to parent"
          )
        end
      end

      violations
    end

    private

    def raises_not_implemented?(root)
      AstBoundedWalk.each_node(root) do |node|
        if node.type == :send && node.children[1] == :raise
          arg = node.children[2]
          if arg.is_a?(AST::Node)
            return true if const_matches?(arg, "NotImplementedError")
            return true if arg.type == :send && arg.children[1] == :new && const_matches?(arg.children[0], "NotImplementedError")
          end
        end
      end
      false
    end

    def const_matches?(node, name)
      return false unless node.is_a?(AST::Node) && node.type == :const
      node.children[1].to_s == name
    end

    def find_parent_method(method_name)
      parent_class = ConstResolver.resolve(
        @parsed_class.superclass,
        scope: ConstResolver.namespace_of(@parsed_class.name),
        map: @class_map,
        exclude: @parsed_class.name
      )
      return nil unless parent_class

      parent_class.methods.find { |m| m.name == method_name }
    end

    def narrows_arguments?(parent_method, child_method)
      parent = signature(parent_method.node)
      child = signature(child_method.node)

      return true if child[:max] < parent[:max] || child[:required] > parent[:required]
      return true unless (child[:required_keys] - parent[:keys]).empty?
      return false if child[:any_keys]

      parent[:any_keys] || !(parent[:keys] - child[:keys]).empty?
    end

    def signature(method_node)
      args = method_node.children[1]
      params = args.is_a?(AST::Node) ? args.children.grep(AST::Node) : []
      forward = (args.is_a?(AST::Node) && args.type == :forward_args) || params.any? { |a| a.type == :forward_arg }
      required = params.count { |a| %i[arg mlhs].include?(a.type) }
      optional = params.count { |a| a.type == :optarg }
      splat = forward || params.any? { |a| a.type == :restarg }

      {
        required: required,
        max: splat ? Float::INFINITY : required + optional,
        required_keys: params.select { |a| a.type == :kwarg }.map { |a| a.children[0] },
        keys: params.select { |a| %i[kwarg kwoptarg].include?(a.type) }.map { |a| a.children[0] },
        any_keys: forward || params.any? { |a| a.type == :kwrestarg }
      }
    end

    def build_violation(description)
      {
        principle: "lsp",
        class_name: @parsed_class.name,
        description: description,
        metrics: @metrics
      }
    end
  end
end
