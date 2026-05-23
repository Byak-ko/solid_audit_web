module Metrics
  class DitMetric
    KNOWN_BASE_CLASSES = %w[
      Object BasicObject ApplicationRecord ActiveRecord::Base
      ApplicationController ActionController::Base
      ApplicationJob ActiveJob::Base
      ApplicationMailer ActionMailer::Base
    ].freeze

    # Guard against bad/cyclic superclass metadata (should not happen in valid Ruby).
    MAX_SUPERCHAIN_STEPS = 256

    def initialize(parsed_class, class_map:)
      @parsed_class = parsed_class
      @class_map = class_map
    end

    def call
      depth = 0
      current = @parsed_class
      steps = 0

      while current.superclass && !KNOWN_BASE_CLASSES.include?(current.superclass)
        steps += 1
        break if steps > MAX_SUPERCHAIN_STEPS

        depth += 1
        parent = @class_map[current.superclass]
        break unless parent
        current = parent
      end

      depth += 1 if current.superclass
      depth
    end
  end
end
