# frozen_string_literal: true

# Depth-first AST walk with a hard cap on visited nodes. Files like Faker ship
# enormous array/hash literals; a full traversal can take minutes otherwise.
module AstBoundedWalk
  MAX_STEPS = ENV.fetch("SOLID_AUDIT_MAX_AST_STEPS", "80000").to_i
  NESTED_SCOPE_TYPES = %i[class module].freeze

  # skip_nested_scopes: do not enter class/module definitions — including the
  # root itself, which happens when a namespace class's whole body is one
  # nested class. Nested classes are parsed as classes of their own, so walking
  # into them from the outer class would count their code twice.
  def self.each_node(root, max_steps: MAX_STEPS, skip_nested_scopes: false)
    return enum_for(:each_node, root, max_steps: max_steps, skip_nested_scopes: skip_nested_scopes) unless block_given?

    steps = 0
    stack = [ root ]
    until stack.empty?
      node = stack.pop
      steps += 1
      break if steps > max_steps
      next unless node.is_a?(AST::Node)
      next if skip_nested_scopes && NESTED_SCOPE_TYPES.include?(node.type)

      yield node
      stack.concat(node.children)
    end
  end
end
