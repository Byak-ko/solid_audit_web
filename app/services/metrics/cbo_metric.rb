module Metrics
  class CboMetric
    def initialize(parsed_class)
      @parsed_class = parsed_class
    end

    def call
      coupled_classes = Set.new

      coupled_classes << @parsed_class.superclass if @parsed_class.superclass
      @parsed_class.includes.each { |i| coupled_classes << i }
      @parsed_class.extends.each { |e| coupled_classes << e }

      collect_instantiations(@parsed_class.class_body_node, coupled_classes)

      coupled_classes.delete(@parsed_class.name)
      coupled_classes.size
    end

    private

    def collect_instantiations(root, coupled)
      AstBoundedWalk.each_node(root, skip_nested_scopes: true) do |node|
        if node.type == :send && node.children[1] == :new && node.children[0].is_a?(AST::Node)
          name = const_name(node.children[0])
          coupled << name if name
        end
      end
    end

    def const_name(node)
      return nil unless node.is_a?(AST::Node) && node.type == :const
      parent = const_name(node.children[0])
      name = node.children[1].to_s
      parent ? "#{parent}::#{name}" : name
    end
  end
end
