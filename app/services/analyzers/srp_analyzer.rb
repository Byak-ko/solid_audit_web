module Analyzers
  class SrpAnalyzer
    WMC_THRESHOLD = 20
    LCOM4_THRESHOLD = 2
    LOC_THRESHOLD = 300

    def initialize(parsed_class, metrics)
      @parsed_class = parsed_class
      @metrics = metrics
    end

    def call
      violations = []

      if @metrics[:wmc] > WMC_THRESHOLD
        violations << build_violation(
          "Class has too many responsibilities (WMC=#{@metrics[:wmc]}, threshold=#{WMC_THRESHOLD})"
        )
      end

      # LCOM4 is intentionally inapplicable to Ruby modules: mixins by design do
      # not share @instance_variables — they operate on the including class's state.
      # Checking ivar-based cohesion for a module always yields inflated LCOM4
      # (each method has its own ivar concerns), producing systematic false positives.
      if @metrics[:lcom4] > LCOM4_THRESHOLD && @parsed_class.kind == :class
        violations << build_violation(
          "Class lacks cohesion — #{@metrics[:lcom4]} disconnected groups of methods (LCOM4=#{@metrics[:lcom4]})"
        )
      end

      # Only flag LOC for classes that actually have methods — namespace wrappers
      # like `class Pry … end` that merely enclose nested classes will have a
      # large node range but no own logic, so flagging them as "too large" is noise.
      if @metrics[:loc] > LOC_THRESHOLD && @parsed_class.methods.any?
        violations << build_violation(
          "Class is too large (LOC=#{@metrics[:loc]}, threshold=#{LOC_THRESHOLD})"
        )
      end

      violations
    end

    private

    def build_violation(description)
      {
        principle: "srp",
        class_name: @parsed_class.name,
        description: description,
        metrics: @metrics
      }
    end
  end
end
