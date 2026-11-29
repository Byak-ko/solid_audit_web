module Research
  # Small, dependency-free statistics toolkit for the research experiments.
  # Every random draw goes through an explicit Random so runs are reproducible.
  module Stats
    module_function

    def mean(xs)
      xs.sum.to_f / xs.size
    end

    def variance(xs, sample: true)
      return 0.0 if xs.size < 2
      m = mean(xs)
      xs.sum { |x| (x - m)**2 } / (sample ? xs.size - 1 : xs.size)
    end

    def sd(xs, sample: true)
      Math.sqrt(variance(xs, sample: sample))
    end

    def covariance(xs, ys, sample: true)
      return 0.0 if xs.size < 2
      mx = mean(xs)
      my = mean(ys)
      xs.zip(ys).sum { |x, y| (x - mx) * (y - my) } / (sample ? xs.size - 1 : xs.size)
    end

    # Linear interpolation between order statistics (Hyndman–Fan type 7, the
    # default in R and NumPy).
    def percentile(xs, p)
      sorted = xs.sort
      h = (sorted.size - 1) * p
      lo = h.floor
      hi = h.ceil
      sorted[lo] + (h - lo) * (sorted[hi] - sorted[lo])
    end

    # 1-based ranks; tied values share the average of their positions.
    def average_ranks(xs)
      order = xs.each_index.sort_by { |i| xs[i] }
      ranks = Array.new(xs.size)
      i = 0
      while i < order.size
        j = i
        j += 1 while j + 1 < order.size && xs[order[j + 1]] == xs[order[i]]
        avg = (i + j) / 2.0 + 1
        (i..j).each { |k| ranks[order[k]] = avg }
        i = j + 1
      end
      ranks
    end

    # Ranks where 1 is the highest value, ties broken by position — used when
    # every project must occupy exactly one place (rank-probability matrix).
    def ordinal_ranks_desc(xs)
      ranks = Array.new(xs.size)
      xs.each_index.sort_by { |i| [ -xs[i], i ] }.each_with_index { |idx, pos| ranks[idx] = pos + 1 }
      ranks
    end

    def pearson(xs, ys)
      sx = sd(xs)
      sy = sd(ys)
      return Float::NAN if sx.zero? || sy.zero?
      covariance(xs, ys) / (sx * sy)
    end

    def spearman(xs, ys)
      pearson(average_ranks(xs), average_ranks(ys))
    end

    # Kendall's tau-b, which corrects for ties in either variable.
    def kendall_tau_b(xs, ys)
      n = xs.size
      concordant = discordant = ties_x = ties_y = 0
      (0...n).each do |i|
        ((i + 1)...n).each do |j|
          dx = xs[i] <=> xs[j]
          dy = ys[i] <=> ys[j]
          ties_x += 1 if dx.zero?
          ties_y += 1 if dy.zero?
          next if dx.zero? || dy.zero?
          dx == dy ? concordant += 1 : discordant += 1
        end
      end
      pairs = n * (n - 1) / 2
      denominator = Math.sqrt((pairs - ties_x).to_f * (pairs - ties_y))
      denominator.zero? ? Float::NAN : (concordant - discordant) / denominator
    end

    def dirichlet(alphas, rng)
      draws = alphas.map { |a| gamma(a, rng) }
      total = draws.sum
      draws.map { |d| d / total }
    end

    # Marsaglia & Tsang (2000); shapes below 1 use the boost
    # Gamma(a) = Gamma(a + 1) * U^(1/a).
    def gamma(shape, rng)
      return gamma(shape + 1, rng) * rng.rand**(1.0 / shape) if shape < 1

      d = shape - 1.0 / 3
      c = 1.0 / Math.sqrt(9 * d)
      loop do
        x = standard_normal(rng)
        v = (1 + c * x)**3
        next if v <= 0
        u = rng.rand
        return d * v if Math.log(u) < 0.5 * x * x + d - d * v + d * Math.log(v)
      end
    end

    def standard_normal(rng)
      u1 = 1.0 - rng.rand # (0, 1] keeps log finite
      u2 = rng.rand
      Math.sqrt(-2 * Math.log(u1)) * Math.cos(2 * Math::PI * u2)
    end
  end
end
