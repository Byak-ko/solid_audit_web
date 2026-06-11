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

      sqale = [ 100 - analysis.tdr_percent.to_f, 0 ].max.round
      ck = analysis.ck_score.to_i
      mi = analysis.maintainability_index.to_i
      halstead = analysis.halstead_health.to_i
      mhf = format_pct(analysis.mood_mhf)
      mif = format_pct(analysis.mood_mif)
      cof = format_pct(analysis.mood_cof)

      consensus_top = analysis.file_reports
                              .where("consensus_count >= 3")
                              .order(consensus_count: :desc, debt_minutes: :desc)
                              .limit(5)
                              .pluck(:file_path)

      <<~PROMPT
        You are a senior Ruby architect. Analyze this project quality report.

        Project: #{analysis.project_name}
        Rating: #{analysis.rating}, TDR: #{analysis.tdr_percent}%
        Total violations: #{analysis.total_violations} across #{analysis.total_files} files
        Violations by principle: SRP=#{counts['srp'] || 0}, OCP=#{counts['ocp'] || 0}, LSP=#{counts['lsp'] || 0}, ISP=#{counts['isp'] || 0}, DIP=#{counts['dip'] || 0}
        Top 5 problematic files: #{top_files}

        Unified Quality Index (0-100, weighted composite of all methodologies): #{analysis.unified_quality_score || "n/a"} (grade #{analysis.unified_grade || "?"})
        Methodology scores (0-100, higher is better):
          - SQALE (TDR-based): #{sqale}
          - C&K threshold score: #{ck}
          - Maintainability Index: #{mi}
          - Halstead Health: #{halstead}
        MOOD: MHF=#{mhf}, MIF=#{mif}, COF=#{cof}
        Files flagged by 3+ methodologies: #{consensus_top.empty? ? "(none)" : consensus_top.join(', ')}

        Provide:
        1. Overall architecture assessment (2-3 sentences). If two or more of the four methodologies agree on the weakest area, state that explicitly (e.g. "According to 3 of 4 methodologies, ...").
        2. Top 3 prioritized refactoring tasks with estimated impact.
        3. The single most important architectural pattern to introduce.

        Max 200 words.
      PROMPT
    end

    def format_pct(value)
      value.nil? ? "n/a" : "#{(value * 100).round}%"
    end
  end
end
