module Ai
  class GeminiClient
    API_URL = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"

    class ApiError < StandardError; end

    def initialize
      @api_key = Rails.application.credentials.gemini_api_key
    end

    def generate(prompt, max_tokens: 500, temperature: 0.3)
      unless @api_key.present?
        Rails.logger.warn "[GeminiClient] No API key configured, skipping AI call"
        return nil
      end

      Rails.logger.info "[GeminiClient] Sending request (max_tokens=#{max_tokens})"
      response = connection.post do |req|
        req.params["key"] = @api_key
        req.headers["Content-Type"] = "application/json"
        req.body = {
          contents: [{ parts: [{ text: prompt }] }],
          generationConfig: { maxOutputTokens: max_tokens, temperature: temperature }
        }.to_json
      end

      Rails.logger.info "[GeminiClient] Response status: #{response.status}"
      parse_response(response)
    rescue Faraday::Error => e
      Rails.logger.error "[GeminiClient] Network error: #{e.message}"
      nil
    rescue ApiError => e
      Rails.logger.error "[GeminiClient] API error: #{e.message}"
      nil
    end

    private

    def connection
      @connection ||= Faraday.new(url: API_URL) do |f|
        f.options.timeout = 30
        f.options.open_timeout = 10
        f.adapter Faraday.default_adapter
      end
    end

    def parse_response(response)
      unless response.success?
        raise ApiError, "HTTP #{response.status}: #{response.body}"
      end

      data = JSON.parse(response.body)
      data.dig("candidates", 0, "content", "parts", 0, "text")
    rescue JSON::ParserError => e
      raise ApiError, "Failed to parse response: #{e.message}"
    end
  end
end
