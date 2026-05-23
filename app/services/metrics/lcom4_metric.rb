module Metrics
  class Lcom4Metric
    def initialize(parsed_class)
      @parsed_class = parsed_class
    end

    def call
      methods = @parsed_class.methods
      ivars = @parsed_class.instance_variables
      return 1 if methods.empty?

      all_elements = methods.map(&:name) + ivars
      return 1 if all_elements.empty?

      uf = UnionFind.new(all_elements)

      methods.each do |method|
        method_ivars = extract_ivars_from_method(method.node)
        method_ivars.each do |ivar|
          uf.union(method.name, ivar) if ivars.include?(ivar)
        end
      end

      uf.component_count
    end

    private

    def extract_ivars_from_method(root)
      ivars = Set.new
      AstBoundedWalk.each_node(root) do |node|
        ivars << node.children[0] if node.type == :ivar || node.type == :ivasgn
      end
      ivars.to_a
    end

    class UnionFind
      def initialize(elements)
        @parent = {}
        @rank = {}
        elements.each do |e|
          @parent[e] = e
          @rank[e] = 0
        end
      end

      # Recursive find with path compression. Do NOT use
      # `@parent[x] = find(@parent[x]) while @parent[x] != x` — in Ruby that is a
      # `while` loop that re-reads @parent[x] but never advances `x`, so after a
      # union (e.g. parent[a]=b, b root) it never terminates.
      def find(x)
        return x if @parent[x] == x

        @parent[x] = find(@parent[x])
      end

      def union(a, b)
        return unless @parent.key?(a) && @parent.key?(b)

        ra = find(a)
        rb = find(b)
        return if ra == rb

        if @rank[ra] < @rank[rb]
          @parent[ra] = rb
        elsif @rank[ra] > @rank[rb]
          @parent[rb] = ra
        else
          @parent[rb] = ra
          @rank[ra] += 1
        end
      end

      def component_count
        @parent.keys.map { |k| find(k) }.uniq.size
      end
    end
  end
end
