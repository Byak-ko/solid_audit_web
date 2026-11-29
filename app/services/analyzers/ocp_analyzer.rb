module Analyzers
  class OcpAnalyzer
    CASE_BRANCH_THRESHOLD = 5
    TYPE_CHECK_THRESHOLD = 4

    TYPE_CHECK_METHODS = %i[is_a? kind_of? instance_of?].freeze

    def initialize(parsed_class, metrics)
      @parsed_class = parsed_class
      @metrics = metrics
    end

    def call
      violations = []
      max_case_branches = 0
      type_check_count = 0

      @parsed_class.methods.each do |method|
        max_case_branches = [ max_case_branches, count_case_branches(method.node) ].max
        type_check_count += count_type_checks(method.node)
      end

      if max_case_branches > CASE_BRANCH_THRESHOLD
        violations << build_violation(
          "Long case statement with #{max_case_branches} branches (threshold=#{CASE_BRANCH_THRESHOLD}) — consider Strategy or polymorphism",
          branches: max_case_branches
        )
      end

      if type_check_count > TYPE_CHECK_THRESHOLD
        violations << build_violation(
          "#{type_check_count} type-checking conditionals (is_a?/kind_of?/.class ==) — violates Open/Closed principle",
          type_checks: type_check_count
        )
      end

      violations
    end

    private

    def count_case_branches(root)
      max = 0
      AstBoundedWalk.each_node(root) do |node|
        if node.type == :case
          whens = node.children.count { |c| c.is_a?(AST::Node) && c.type == :when }
          max = [ max, whens ].max
        end
      end
      max
    end

    def count_type_checks(root)
      count = 0
      AstBoundedWalk.each_node(root) do |node|
        if node.type == :send && TYPE_CHECK_METHODS.include?(node.children[1])
          count += 1
        end
        if node.type == :send && node.children[1] == :== && class_comparison?(node)
          count += 1
        end
      end
      count
    end

    def class_comparison?(node)
      node.children.any? do |child|
        child.is_a?(AST::Node) && child.type == :send && child.children[1] == :class
      end
    end

    def build_violation(description, branches: 0, type_checks: 0)
      {
        principle: "ocp",
        class_name: @parsed_class.name,
        description: description,
        ocp_branches: branches,
        type_check_count: type_checks,
        metrics: @metrics
      }
    end
  end
end
