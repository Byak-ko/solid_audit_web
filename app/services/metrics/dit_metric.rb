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

    # Each ancestor counts once. A parent that is not part of the analysed code
    # (a gem or framework class) ends the chain and counts as one level, the
    # same as the known framework bases.
    def call
      depth = 0
      current = @parsed_class

      MAX_SUPERCHAIN_STEPS.times do
        return depth unless current.superclass

        depth += 1
        return depth if KNOWN_BASE_CLASSES.include?(current.superclass)

        parent = ConstResolver.resolve(
          current.superclass,
          scope: ConstResolver.namespace_of(current.name),
          map: @class_map,
          exclude: current.name
        )
        return depth unless parent

        current = parent
      end
      depth
    end
  end
end
