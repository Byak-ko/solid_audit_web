module Metrics
  class LocMetric
    def initialize(parsed_class)
      @parsed_class = parsed_class
    end

    def call
      lines = @parsed_class.source_lines
      return 0 if lines.empty?

      lines.count do |line|
        stripped = line.strip
        stripped.length > 0 && !comment_line?(stripped)
      end
    end

    private

    def comment_line?(stripped)
      stripped.start_with?("#")
    end
  end
end
