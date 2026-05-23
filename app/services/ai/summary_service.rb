module Ai
  class SummaryService
    def initialize(client: GeminiClient.new)
      @client = client
    end

    def call(analysis)
      Rails.logger.info "[SummaryService] Generating summary for analysis ##{analysis.id} (#{analysis.project_name})"
      prompt = build_prompt(analysis)
      result = @client.generate(prompt, max_tokens: 500)
      Rails.logger.info "[SummaryService] #{result ? 'Got summary' : 'No response (skipped)'} for analysis ##{analysis.id}"
      result
    end

    private

    def build_prompt(analysis)
      counts = analysis.violations.group(:principle).count
      top_files = analysis.top_files_by_debt(5).map { |f| "#{f.file_path} (debt=#{f.debt_minutes}min)" }.join(", ")

      <<~PROMPT
        You are a senior Ruby architect. Analyze this project quality report.

        Project: #{analysis.project_name}
        Rating: #{analysis.rating}, TDR: #{analysis.tdr_percent}%
        Total violations: #{analysis.total_violations} across #{analysis.total_files} files
        Violations by principle: SRP=#{counts['srp'] || 0}, OCP=#{counts['ocp'] || 0}, LSP=#{counts['lsp'] || 0}, ISP=#{counts['isp'] || 0}, DIP=#{counts['dip'] || 0}
        Top 5 problematic files: #{top_files}

        Provide:
        1. Overall architecture assessment (2-3 sentences)
        2. Top 3 prioritized refactoring tasks with estimated impact
        3. The single most important architectural pattern to introduce

        Max 200 words.
      PROMPT
    end
  end
end
