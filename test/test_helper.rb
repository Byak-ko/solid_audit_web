ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    def parse_ruby(source)
      Tempfile.create([ "sample", ".rb" ]) do |f|
        f.write(source)
        f.flush
        Parser::FileParser.new(f.path).call
      end
    end

    def parsed_class(source, name)
      parse_ruby(source).find { |c| c.name == name } or raise "class #{name} not parsed"
    end
  end
end
