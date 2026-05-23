module Analyzers
  class IspAnalyzer
    MODULE_METHOD_THRESHOLD = 10
    USAGE_RATIO_THRESHOLD = 0.3

    def initialize(parsed_class, metrics, all_classes: [])
      @parsed_class = parsed_class
      @metrics = metrics
      @all_classes = all_classes
    end

    def call
      violations = []

      if is_module? && method_count > MODULE_METHOD_THRESHOLD
        violations << build_violation(
          "Module '#{@parsed_class.name}' has #{method_count} methods (threshold=#{MODULE_METHOD_THRESHOLD}) — consider splitting into smaller interfaces"
        )
      end

      @parsed_class.includes.each do |included_module|
        mod = find_module(included_module)
        next unless mod

        mod_methods = mod.methods.map(&:name).to_set
        next if mod_methods.empty?

        used = methods_used_from_module(mod_methods)
        ratio = used.size.to_f / mod_methods.size

        if ratio < USAGE_RATIO_THRESHOLD
          violations << build_violation(
            "Class uses only #{(ratio * 100).round(0)}% of '#{included_module}' methods (#{used.size}/#{mod_methods.size}) — violates Interface Segregation"
          )
        end
      end

      violations
    end

    private

    def is_module?
      @parsed_class.kind == :module
    end

    def method_count
      @parsed_class.methods.size
    end

    def find_module(name)
      @all_classes.find { |c| c.name == name }
    end

    def methods_used_from_module(mod_methods)
      used = Set.new
      @parsed_class.methods.each do |method|
        collect_method_calls(method.node, mod_methods, used)
      end
      used
    end

    def collect_method_calls(root, target_methods, used)
      AstBoundedWalk.each_node(root) do |node|
        if node.type == :send && node.children[0].nil? && target_methods.include?(node.children[1])
          used << node.children[1]
        end
      end
    end

    def build_violation(description)
      {
        principle: "isp",
        class_name: @parsed_class.name,
        description: description,
        metrics: @metrics
      }
    end
  end
end
