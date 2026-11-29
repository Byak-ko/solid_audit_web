module Quality
  # Brito e Abreu's MOOD metrics, computed once at the end of analysis from
  # the in-memory list of `Parser::FileParser::ParsedClass` objects.
  #
  #  - MHF: ratio of private/protected methods to all methods.
  #  - AHF: deliberately skipped (Ruby has no formal field declarations;
  #         encoding it as 1.0 or via attr_* macros would be misleading).
  #  - MIF: inherited methods divided by total methods available to a class.
  #  - COF: client relations between analysed classes (inheritance excluded)
  #         divided by the maximum possible n * (n - 1).
  class MoodCalculator
    Result = Struct.new(:mhf, :mif, :cof, :ahf, keyword_init: true)

    def initialize(all_parsed)
      @classes   = all_parsed.select { |c| c.kind == :class }
      @class_map = @classes.each_with_object({}) { |c, h| h[c.name] = c }
    end

    def call
      Result.new(
        mhf: method_hiding_factor,
        ahf: nil,
        mif: method_inheritance_factor,
        cof: coupling_factor
      )
    end

    private

    def method_hiding_factor
      total = 0
      hidden = 0
      @classes.each do |klass|
        klass.methods.each do |m|
          total += 1
          hidden += 1 if m.visibility != :public
        end
      end
      total.zero? ? 0.0 : (hidden.to_f / total).round(3)
    end

    def method_inheritance_factor
      own = 0
      inherited = 0
      @classes.each do |klass|
        own += klass.methods.size
        inherited += inherited_method_count(klass)
      end
      denominator = own + inherited
      denominator.zero? ? 0.0 : (inherited.to_f / denominator).round(3)
    end

    def inherited_method_count(klass)
      count = 0
      current = klass
      visited = Set.new([ klass.name ])
      256.times do
        break unless current.superclass

        parent = ConstResolver.resolve(
          current.superclass,
          scope: ConstResolver.namespace_of(current.name),
          map: @class_map,
          exclude: current.name
        )
        break if parent.nil? || visited.include?(parent.name)

        visited << parent.name
        count += parent.methods.size
        current = parent
      end
      count
    end

    def coupling_factor
      n = @classes.size
      return 0.0 if n < 2

      couplings = @classes.sum { |klass| suppliers_of(klass).size }
      (couplings.to_f / (n * (n - 1))).clamp(0.0, 1.0).round(3)
    end

    def suppliers_of(klass)
      parent = klass.superclass && resolve(klass.superclass, ConstResolver.namespace_of(klass.name), klass.name)
      excluded = [ klass.name, parent&.name ].compact
      referenced_constants(klass.class_body_node).filter_map do |name|
        supplier = resolve(name, klass.name, nil)
        supplier.name if supplier && !excluded.include?(supplier.name)
      end.uniq
    end

    def resolve(name, scope, exclude)
      ConstResolver.resolve(name, scope: scope, map: @class_map, exclude: exclude)
    end

    def referenced_constants(body)
      names = []
      stack = [ body ]
      steps = 0
      until stack.empty? || steps >= AstBoundedWalk::MAX_STEPS
        node = stack.pop
        steps += 1
        next unless node.is_a?(AST::Node)
        next if AstBoundedWalk::NESTED_SCOPE_TYPES.include?(node.type)

        if node.type == :const
          name = const_name(node)
          names << name if name
        else
          stack.concat(node.children)
        end
      end
      names
    end

    def const_name(node)
      return nil unless node.is_a?(AST::Node) && node.type == :const

      parent = const_name(node.children[0])
      parent ? "#{parent}::#{node.children[1]}" : node.children[1].to_s
    end
  end
end
