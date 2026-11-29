module Metrics
  class WmcMetric
    # McCabe decision points. A `case` adds one path per `when`, so the `case`
    # node itself is not counted; each rescue clause (`resbody`) is a branch.
    BRANCH_TYPES = %i[if when while until while_post until_post for resbody in_pattern].freeze
    LOGICAL_OPS = %i[and or].freeze

    def initialize(parsed_class)
      @parsed_class = parsed_class
    end

    def call
      stats[:wmc]
    end

    # Single pass over public method ASTs (used by MetricsCollector for both wmc and avg_cc).
    def stats
      public_methods = @parsed_class.methods.select { |m| m.visibility == :public }
      return { wmc: 1, avg_cc: 1.0 } if public_methods.empty?

      complexities = public_methods.map { |m| cyclomatic_complexity(m.node) }
      total = complexities.sum
      { wmc: total, avg_cc: total.to_f / complexities.size }
    end

    private

    def cyclomatic_complexity(node)
      cc = 1
      AstBoundedWalk.each_node(node) do |n|
        cc += 1 if BRANCH_TYPES.include?(n.type)
        cc += 1 if LOGICAL_OPS.include?(n.type)
      end
      cc
    end
  end
end
