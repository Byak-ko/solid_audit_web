# frozen_string_literal: true

# Depth-first AST walk with a hard cap on visited nodes. Files like Faker ship
# enormous array/hash literals; a full traversal can take minutes otherwise.
module AstBoundedWalk
  MAX_STEPS = ENV.fetch("SOLID_AUDIT_MAX_AST_STEPS", "80000").to_i

  def self.each_node(root, max_steps: MAX_STEPS)
    return enum_for(:each_node, root, max_steps: max_steps) unless block_given?

    steps = 0
    stack = [root]
    until stack.empty?
      node = stack.pop
      steps += 1
      break if steps > max_steps
      next unless node.is_a?(AST::Node)

      yield node
      stack.concat(node.children)
    end
  end
end
