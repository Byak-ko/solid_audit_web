module Quality
  # Brito e Abreu's MOOD metrics, computed once at the end of analysis from
  # the in-memory list of `Parser::FileParser::ParsedClass` objects.
  #
  #  - MHF: ratio of private/protected methods to all methods.
  #  - AHF: deliberately skipped (Ruby has no formal field declarations;
  #         encoding it as 1.0 or via attr_* macros would be misleading).
  #  - MIF: inherited methods divided by total methods available to a class.
  #  - COF: actual class-to-class couplings divided by maximum possible.
  class MoodCalculator
    Result = Struct.new(:mhf, :mif, :cof, :ahf, keyword_init: true)

    def initialize(all_parsed, analysis:, class_map: nil)
      @classes   = all_parsed.select { |c| c.kind == :class }
      @class_map = class_map || @classes.each_with_object({}) { |c, h| h[c.name] = c }
      @analysis  = analysis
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
      current = klass.superclass
      steps = 0
      visited = Set.new
      while current && !visited.include?(current) && steps < 256
        visited << current
        steps += 1
        parent = @class_map[current]
        break unless parent
        count += parent.methods.size
        current = parent.superclass
      end
      count
    end

    # Approximation: use the per-file CBO already persisted by the runner
    # (the file_reports.cbo column = max CBO across classes in that file)
    # divided by the theoretical n*(n-1) maximum coupling among analysed classes.
    def coupling_factor
      n = @classes.size
      return 0.0 if n < 2

      max_possible = n * (n - 1)
      actual = @analysis.file_reports.sum(:cbo).to_f
      (actual / max_possible).clamp(0.0, 1.0).round(3)
    end
  end
end
