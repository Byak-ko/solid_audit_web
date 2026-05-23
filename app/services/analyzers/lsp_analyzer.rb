module Analyzers
  class LspAnalyzer
    def initialize(parsed_class, metrics, all_classes: [])
      @parsed_class = parsed_class
      @metrics = metrics
      @all_classes = all_classes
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
      parent_class = @all_classes.find { |c| c.name == @parsed_class.superclass }
      return nil unless parent_class

      parent_class.methods.find { |m| m.name == method_name }
    end

    def narrows_arguments?(parent_method, child_method)
      parent_args = count_args(parent_method.node)
      child_args = count_args(child_method.node)
      child_args < parent_args
    end

    def count_args(method_node)
      args_node = method_node.children[1]
      return 0 unless args_node.is_a?(AST::Node) && args_node.type == :args
      args_node.children.size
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
