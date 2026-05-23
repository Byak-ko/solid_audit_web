module Ai
  class SuggestionService
    def initialize(client: GeminiClient.new)
      @client = client
    end

    def call(violation)
      Rails.logger.info "[SuggestionService] Generating suggestion for violation ##{violation.id} (#{violation.principle.upcase}, #{violation.severity})"
      file_report = violation.file_report
      prompt = build_prompt(violation, file_report)
      result = @client.generate(prompt)
      Rails.logger.info "[SuggestionService] #{result ? 'Got response' : 'No response (skipped)'} for violation ##{violation.id}"
      result
    end

    private

    def build_prompt(violation, file_report)
      <<~PROMPT
        You are a Ruby expert. Analyze this SOLID violation and provide a concise refactoring suggestion.

        Principle violated: #{violation.principle.upcase}
        Class: #{violation.class_name}
        File: #{file_report.file_path}
        Description: #{violation.description}
        Metrics: WMC=#{file_report.wmc}, LCOM4=#{file_report.lcom4}, CBO=#{file_report.cbo}, LOC=#{file_report.loc}

        Provide:
        1. One-sentence explanation of why this is a problem
        2. Specific refactoring pattern to apply (Strategy/Extract Class/DI/etc.)
        3. A brief Ruby code example showing the fix (max 15 lines)

        Be concise.
      PROMPT
    end
  end
end
