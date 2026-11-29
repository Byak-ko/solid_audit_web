module Research
  class Hypotheses
    Verdict = Struct.new(:code, :title, :supported, :evidence, :criterion, keyword_init: true)

    def initialize(result)
      @r = result
    end

    def call
      [ h1, h2, h3, h6, h7, h8 ].compact
    end

    private

    def pct(v, digits = 1)
      v.nil? ? "–" : "#{(v * 100).round(digits)} %"
    end

    def num(v, digits = 2)
      v.nil? ? "–" : v.round(digits).to_s
    end

    def h1
      rows = @r[:contributions].select { |c| c[:effective] }
      gap = rows.max_by { |c| (c[:effective] - c[:nominal]).abs }
      return unless gap
      Verdict.new(
        code: "H1", title: "Effective weights differ from the nominal ones",
        supported: (gap[:effective] - gap[:nominal]).abs >= 0.15,
        evidence: "#{gap[:component]}: nominal #{pct(gap[:nominal], 0)}, effective #{pct(gap[:effective])} " \
                  "(95 % CI #{pct(gap[:ci_low])} – #{pct(gap[:ci_high])})",
        criterion: "Largest gap between nominal weight and share of IQ variance is at least 15 points"
      )
    end

    def h2
      oat = @r[:oat].select { |o| o[:delta].to_f.abs == 0.25 }
      local = @r[:montecarlo][:local][:summary]
      min_tau = oat.map { |o| o[:tau].to_f }.min
      Verdict.new(
        code: "H2", title: "Ranking is stable under moderate weight changes",
        supported: min_tau.to_f >= 0.8 && local[:share_tau_ge_08].to_f >= 0.9,
        evidence: "min τ at ±25 % = #{num(min_tau, 3)}; P(τ ≥ 0.8) under local noise = #{pct(local[:share_tau_ge_08])}",
        criterion: "τ ≥ 0.8 for every single weight changed by ±25 % and P(τ ≥ 0.8) ≥ 90 % under local noise"
      )
    end

    def h3
      summary = @r[:variants][:summary].to_h { |v| [ v[:key], v ] }
      distinct = @r[:variants][:projects].group_by { |v| v[:key] }.transform_values { |vs| vs.map { |v| v[:scores][:ck].to_f.round }.uniq.size }
      worst = summary.dig("B0", :component_sd, :ck).to_f
      others = %w[V1 V2].map { |k| [ summary.dig(k, :component_sd, :ck).to_f, distinct[k].to_i ] }
      Verdict.new(
        code: "H3", title: "Worst-file aggregation separates projects poorly",
        supported: others.any? { |sd, d| d > distinct["B0"].to_i || sd > worst },
        evidence: "σ C&K: worst file #{num(worst, 1)} (#{distinct['B0']} values), mean #{num(others[0][0], 1)} (#{others[0][1]}), " \
                  "90th percentile #{num(others[1][0], 1)} (#{others[1][1]})",
        criterion: "Mean or 90th-percentile aggregation gives more distinct C&K scores or a wider spread"
      )
    end

    def h6
      b = @r[:benchmark] or return
      shares = b[:thresholds].map { |t| [ t[:metric].upcase, t[:system_shares][:warning].to_f ] }
      target = b[:target_shares][:warning].to_f
      lo = shares.min_by(&:last)
      hi = shares.max_by(&:last)
      Verdict.new(
        code: "H6", title: "System C&K thresholds are calibrated unevenly",
        supported: lo[1] <= target / 2 && hi[1] >= target * 2,
        evidence: "files flagged “warning” or worse: #{pct(lo[1])} for #{lo[0]} up to #{pct(hi[1])} for #{hi[0]} (target #{pct(target, 0)})",
        criterion: "Some metric flags at most half and some at least twice the target share of files"
      )
    end

    def h7
      c = @r.dig(:benchmark, :correlations) or return
      labels = c[:labels]
      loc = labels.index("loc")
      size = ->(m) { c[:pooled][labels.index(m)][loc].to_f }
      others = %w[wmc cbo lcom4 dit rfc debt_minutes].map { |m| labels.index(m) }
      partial = %w[mi halstead_bugs].flat_map { |m| others.map { |j| c[:partial_loc][labels.index(m)][j].to_f.abs } }.max
      Verdict.new(
        code: "H7", title: "MI and Halstead mostly measure file size",
        supported: size.("mi").abs >= 0.8 && size.("halstead_bugs").abs >= 0.8 && partial < 0.3,
        evidence: "ρ(MI, LOC) = #{num(size.('mi'))}, ρ(B, LOC) = #{num(size.('halstead_bugs'))}; " \
                  "largest |ρ| with C&K and debt once LOC is controlled = #{num(partial)}",
        criterion: "|ρ| with LOC ≥ 0.8 and every partial |ρ| with C&K metrics and debt < 0.3"
      )
    end

    def h8
      rho = @r[:variants][:summary].to_h { |v| [ v[:key], v[:size_rho] ] }
      return if rho["B0"].nil? || rho["V3"].nil?
      Verdict.new(
        code: "H8", title: "IQ penalises size mainly through the security penalty",
        supported: rho["B0"].to_f <= -0.5 && rho["V3"].to_f.abs < 0.3,
        evidence: "ρ(LOC, IQ) = #{num(rho['B0'])} in the system, #{num(rho['V3'])} with size-adjusted security, " \
                  "#{num(rho['V7'])} with calibrated thresholds as well",
        criterion: "ρ(LOC, IQ) ≤ −0.5 in the system and |ρ| < 0.3 once the security penalty is scaled to size"
      )
    end
  end
end
