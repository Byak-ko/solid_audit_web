module Metrics
  class LocMetric
    def self.count(lines)
      total = 0
      in_block_comment = false

      lines.each do |raw|
        line = raw.valid_encoding? ? raw : raw.scrub
        if in_block_comment
          in_block_comment = false if line.start_with?("=end")
          next
        end
        break if line.chomp == "__END__"

        if line.start_with?("=begin")
          in_block_comment = true
          next
        end

        stripped = line.strip
        total += 1 unless stripped.empty? || stripped.start_with?("#")
      end

      total
    end

    def initialize(parsed_class)
      @parsed_class = parsed_class
    end

    def call
      self.class.count(@parsed_class.source_lines)
    end
  end
end
