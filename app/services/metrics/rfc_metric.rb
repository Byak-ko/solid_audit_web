module Metrics
  class RfcMetric
    def initialize(parsed_class)
      @parsed_class = parsed_class
    end

    def call
      own_methods = @parsed_class.methods.map(&:name).to_set
      external_calls = Set.new

      @parsed_class.methods.each do |method|
        collect_calls(method.node, own_methods, external_calls)
      end

      own_methods.size + external_calls.size
    end

    private

    def collect_calls(root, own_methods, external_calls)
      AstBoundedWalk.each_node(root) do |node|
        if node.type == :send
          receiver = node.children[0]
          method_name = node.children[1]
          if receiver.nil?
            external_calls << method_name unless own_methods.include?(method_name)
          else
            external_calls << :"#{receiver_name(receiver)}.#{method_name}"
          end
        end
      end
    end

    def receiver_name(node)
      return "self" unless node.is_a?(AST::Node)

      case node.type
      when :self then "self"
      when :const then const_name(node)
      when :lvar, :ivar then node.children[0].to_s
      when :send then "call"
      else "expr"
      end
    end

    def const_name(node)
      return "" unless node.is_a?(AST::Node) && node.type == :const
      parent = const_name(node.children[0])
      name = node.children[1].to_s
      parent.empty? ? name : "#{parent}::#{name}"
    end
  end
end
