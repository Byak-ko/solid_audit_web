# frozen_string_literal: true

# Resolves a constant reference the way Ruby's lexical lookup does, against the
# classes/modules found in the analysed code: `Base` referenced from inside
# A::B is tried as A::B::Base, then A::Base, then Base.
module ConstResolver
  module_function

  def resolve(name, scope:, map:, exclude: nil)
    return nil if name.blank?

    parts = scope.to_s.split("::")
    parts.size.downto(0) do |i|
      candidate = (parts.first(i) + [ name ]).join("::")
      next if candidate == exclude

      found = map[candidate]
      return found if found
    end
    nil
  end

  def namespace_of(full_name)
    full_name.to_s.split("::")[0...-1].join("::")
  end
end
