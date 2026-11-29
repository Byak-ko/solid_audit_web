module Research
  # Static SVG figures for the thesis. Dependency-free and deterministic: the
  # same results always produce byte-identical files. Styling follows one
  # spec — thin marks, hairline solid grid, surface rings on dots, text in ink
  # tokens (never the series colour), a legend whenever there are 2+ series,
  # and a marker shape per series so identity survives greyscale printing.
  module SvgCharts
    FONT = "DejaVu Sans, Arial, Helvetica, sans-serif".freeze
    INK = { primary: "#0b0b0b", secondary: "#52514e", muted: "#898781" }.freeze
    GRID = "#e1e0d9".freeze
    AXIS = "#c3c2b7".freeze
    SURFACE = "#ffffff".freeze
    CONTEXT = "#c3c2b7".freeze
    SERIES = [ "#2a78d6", "#eb6834", "#1baf7a" ].freeze
    SHAPES = %i[circle square diamond].freeze
    SEQUENTIAL = %w[#cde2fb #b7d3f6 #9ec5f4 #86b6ef #6da7ec #5598e7 #3987e5 #2a78d6 #256abf #1c5cab #184f95 #104281 #0d366b].freeze

    # Minimal SVG document builder.
    class Canvas
      def initialize(width, height)
        @width = width
        @height = height
        @parts = []
      end

      def rect(x, y, w, h, fill:, stroke: nil, stroke_width: 1, rx: 0, title: nil)
        attrs = { x: r(x), y: r(y), width: r(w), height: r(h), fill: fill, rx: rx }
        attrs.merge!(stroke: stroke, "stroke-width": stroke_width) if stroke
        element("rect", attrs, title)
      end

      def line(x1, y1, x2, y2, stroke:, width: 1)
        element("line", { x1: r(x1), y1: r(y1), x2: r(x2), y2: r(y2), stroke: stroke, "stroke-width": width, "stroke-linecap": "round" })
      end

      def polyline(points, stroke:, width: 2)
        pts = points.map { |x, y| "#{r(x)},#{r(y)}" }.join(" ")
        element("polyline", { points: pts, fill: "none", stroke: stroke, "stroke-width": width,
                              "stroke-linejoin": "round", "stroke-linecap": "round" })
      end

      # Filled marker with a 2px surface ring so overlapping dots stay legible.
      def marker(shape, x, y, size:, fill:, title: nil)
        ring = { stroke: SURFACE, "stroke-width": 2 }
        case shape
        when :circle
          element("circle", { cx: r(x), cy: r(y), r: size, fill: fill }.merge(ring), title)
        when :square
          element("rect", { x: r(x - size), y: r(y - size), width: size * 2, height: size * 2, fill: fill }.merge(ring), title)
        when :diamond
          d = size * 1.3
          pts = [ [ x, y - d ], [ x + d, y ], [ x, y + d ], [ x - d, y ] ].map { |px, py| "#{r(px)},#{r(py)}" }.join(" ")
          element("polygon", { points: pts, fill: fill }.merge(ring), title)
        end
      end

      def text(x, y, content, size: 12, fill: INK[:secondary], anchor: "start", weight: 400, rotate: nil)
        attrs = { x: r(x), y: r(y), "font-size": size, fill: fill, "text-anchor": anchor, "font-weight": weight }
        attrs[:transform] = "rotate(#{rotate} #{r(x)} #{r(y)})" if rotate
        @parts << "<text #{attributes(attrs)}>#{escape(content)}</text>"
      end

      def to_s
        <<~SVG
          <svg xmlns="http://www.w3.org/2000/svg" width="#{@width}" height="#{@height}" viewBox="0 0 #{@width} #{@height}" font-family="#{FONT}">
          <rect width="100%" height="100%" fill="#{SURFACE}"/>
          #{@parts.join("\n")}
          </svg>
        SVG
      end

      private

      def element(name, attrs, title = nil)
        @parts << (title ? "<#{name} #{attributes(attrs)}><title>#{escape(title)}</title></#{name}>" : "<#{name} #{attributes(attrs)}/>")
      end

      def attributes(attrs)
        attrs.map { |k, v| "#{k}=\"#{escape(v)}\"" }.join(" ")
      end

      def escape(value)
        value.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;")
      end

      def r(v)
        v.to_f.round(2)
      end
    end

    module_function

    def scale(value, domain, range)
      d0, d1 = domain
      r0, r1 = range
      r0 + (value.to_f - d0) / (d1 - d0) * (r1 - r0)
    end

    def fmt(value, digits = 1)
      format("%.#{digits}f", value).sub(".", ",")
    end

    def x_axis(svg, left, right, bottom, top, domain, ticks, label: nil, suffix: "")
      ticks.each do |t|
        x = scale(t, domain, [ left, right ])
        svg.line(x, top, x, bottom, stroke: GRID)
        svg.text(x, bottom + 16, "#{t.is_a?(Float) ? fmt(t) : t}#{suffix}", size: 11, fill: INK[:muted], anchor: "middle")
      end
      svg.line(left, bottom, right, bottom, stroke: AXIS)
      svg.text((left + right) / 2.0, bottom + 34, label, size: 12, fill: INK[:secondary], anchor: "middle") if label
    end

    # Rough advance width of DejaVu Sans / Arial text; enough to size margins
    # so labels are never clipped.
    def text_width(text, size = 12)
      text.to_s.length * size * 0.62
    end

    def label_margin(labels, size = 12)
      labels.map { |l| text_width(l, size) }.max + 24
    end

    def legend(svg, x, y, entries)
      entries.each do |entry|
        if entry[:shape] == :whisker
          svg.line(x, y - 4, x + 10, y - 4, stroke: entry[:color], width: 1.2)
          [ x, x + 10 ].each { |wx| svg.line(wx, y - 8, wx, y, stroke: entry[:color], width: 1.2) }
        else
          svg.marker(entry[:shape], x + 5, y - 4, size: 4.5, fill: entry[:color])
        end
        svg.text(x + 16, y, entry[:label], size: 12, fill: INK[:secondary])
        x += 36 + text_width(entry[:label])
      end
    end

    # Beeswarm-lite: a dot that would overlap its left neighbour moves to the
    # next free lane above or below the row line, so every project stays visible.
    def dodge(xs, min_gap: 9.5, lanes: [ 0, -7, 7, -14, 14 ])
      last_x = {}
      xs.map do |x|
        lane = lanes.find { |l| last_x[l].nil? || x - last_x[l] >= min_gap } || lanes.first
        last_x[lane] = x
        lane
      end
    end

    # One row per group; each dot is a project. Shows how far a score spreads
    # across the sample — a row squeezed into a narrow band cannot rank projects.
    def strip_plot(rows, x_label:, domain: [ 0, 100 ], ticks: [ 0, 20, 40, 60, 80, 100 ])
      left = label_margin(rows.map { |r| r[:label] })
      row_h = 48
      plot_w = 560
      right = left + plot_w
      width = (right + 80).round
      top = 20
      bottom = top + rows.size * row_h
      height = bottom + 50
      svg = Canvas.new(width, height)

      x_axis(svg, left, right, bottom, top, domain, ticks, label: x_label)
      rows.each_with_index do |row, i|
        cy = top + row_h * i + row_h / 2.0
        values = row[:values].map { |v| v[:value] }
        svg.text(left - 14, cy + 4, row[:label], size: 12, fill: INK[:primary], anchor: "end")
        svg.line(scale(values.min, domain, [ left, right ]), cy, scale(values.max, domain, [ left, right ]), cy, stroke: AXIS, width: 1)
        sorted = row[:values].sort_by { |v| v[:value] }
        xs = sorted.map { |v| scale(v[:value], domain, [ left, right ]) }
        sorted.zip(xs, dodge(xs)).each do |v, x, lane|
          svg.marker(:circle, x, cy + lane, size: 4.5, fill: SERIES[0], title: "#{v[:name]}: #{fmt(v[:value])}")
        end
        svg.text(right + 12, cy + 4, "#{fmt(values.min, 0)}–#{fmt(values.max, 0)}", size: 11, fill: INK[:muted])
      end
      svg.to_s
    end

    # Paired horizontal bars: a context series (grey) against the series the
    # figure is about (blue), value labels at the bar tips. Optional intervals
    # ([low, high] per category) draw a confidence whisker on the focus bar.
    def paired_bars(categories, context:, focus:, x_label:, suffix: " %", intervals: nil)
      left = label_margin(categories)
      plot_w = 560
      right = left + plot_w
      width = (right + 40).round
      group_h = 54
      bar_h = 14
      top = 44
      bottom = top + categories.size * group_h
      height = bottom + 50
      all = context[:values] + focus[:values] + (intervals || []).flatten.compact
      lo = [ all.min, 0 ].min
      hi = [ all.max, 0 ].max
      span = hi - lo
      domain = [ lo - span * 0.02, hi + span * 0.16 ]
      svg = Canvas.new(width, height)

      legend(svg, left, 22, [ { label: context[:label], color: CONTEXT, shape: :square },
                                { label: focus[:label], color: SERIES[0], shape: :square } ] +
                              (intervals ? [ { label: "95 % ДІ", color: INK[:secondary], shape: :whisker } ] : []))
      step = span > 60 ? 20 : 10
      ticks = ((domain[0] / step).ceil..(domain[1] / step).floor).map { |k| k * step }
      x_axis(svg, left, right, bottom, top, domain, ticks, label: x_label, suffix: suffix)
      zero = scale(0, domain, [ left, right ])
      sx = ->(v) { scale(v, domain, [ left, right ]) }

      categories.each_with_index do |cat, i|
        gy = top + group_h * i
        svg.text(left - 14, gy + group_h / 2.0 + 4, cat, size: 12, fill: INK[:primary], anchor: "end")
        [ [ context, CONTEXT, 0 ], [ focus, SERIES[0], 1 ] ].each do |series, color, k|
          v = series[:values][i]
          y = gy + 10 + k * (bar_h + 2)
          x = sx.(v)
          svg.rect([ zero, x ].min, y, (x - zero).abs, bar_h, fill: color, rx: 2, title: "#{cat} — #{series[:label]}: #{fmt(v)}#{suffix}")
          tip = x
          if k == 1 && intervals && intervals[i]&.none?(&:nil?)
            low, high = intervals[i]
            cy = y + bar_h / 2.0
            svg.line(sx.(low), cy, sx.(high), cy, stroke: INK[:secondary], width: 1.2)
            [ low, high ].each { |b| svg.line(sx.(b), cy - 4, sx.(b), cy + 4, stroke: INK[:secondary], width: 1.2) }
            tip = v >= 0 ? [ x, sx.(high) ].max : [ x, sx.(low) ].min
          end
          svg.text(v >= 0 ? tip + 6 : tip - 6, y + bar_h - 3, "#{fmt(v)}#{suffix}", size: 11, fill: INK[:secondary], anchor: v >= 0 ? "start" : "end")
        end
      end
      svg.line(zero, top, zero, bottom, stroke: AXIS)
      svg.to_s
    end

    # Small multiples sharing one y-scale: one panel per component, so the
    # panels can be compared without five competing colours.
    def line_panels(panels, x_ticks:, y_domain:, x_label:, y_label:, x_suffix: "%")
      cols = 3
      pw = 240
      ph = 170
      gap_x = 64
      gap_y = 64
      pad_left = 56
      width = pad_left + cols * pw + (cols - 1) * gap_x + 20
      rows = (panels.size / cols.to_f).ceil
      height = 30 + rows * ph + (rows - 1) * gap_y + 60
      svg = Canvas.new(width, height)
      y_ticks = y_ticks_for(y_domain)

      panels.each_with_index do |panel, i|
        left = pad_left + (i % cols) * (pw + gap_x)
        top = 30 + (i / cols) * (ph + gap_y)
        right = left + pw
        bottom = top + ph
        svg.text(left, top - 10, panel[:title], size: 12, fill: INK[:primary], weight: 600)
        y_ticks.each do |t|
          y = scale(t, y_domain, [ bottom, top ])
          svg.line(left, y, right, y, stroke: GRID)
          svg.text(left - 8, y + 4, fmt(t, 2), size: 10, fill: INK[:muted], anchor: "end") if (i % cols).zero?
        end
        x_domain = [ x_ticks.first, x_ticks.last ]
        x_ticks.each do |t|
          svg.text(scale(t, x_domain, [ left, right ]), bottom + 16, "#{t.positive? ? '+' : ''}#{t}#{x_suffix}", size: 10,
                   fill: INK[:muted], anchor: "middle")
        end
        svg.line(left, bottom, right, bottom, stroke: AXIS)
        pts = panel[:points].map { |x, y| [ scale(x, x_domain, [ left, right ]), scale(y, y_domain, [ bottom, top ]) ] }
        svg.polyline(pts, stroke: SERIES[0])
        panel[:points].zip(pts).each do |(x, y), (px, py)|
          svg.marker(:circle, px, py, size: 4, fill: SERIES[0], title: "#{panel[:title]}, δ = #{x}%: τ = #{fmt(y, 3)}")
        end
      end
      svg.text(width / 2.0, height - 12, x_label, size: 12, fill: INK[:secondary], anchor: "middle")
      svg.text(16, (height - 30) / 2.0, y_label, size: 12, fill: INK[:secondary], anchor: "middle", rotate: -90)
      svg.to_s
    end

    def y_ticks_for(domain)
      lo, hi = domain
      step = (hi - lo) > 0.5 ? 0.2 : 0.1
      first = (lo / step).ceil
      last = (hi / step).floor
      (first..last).map { |k| (k * step).round(2) }
    end

    # Side-by-side matrices of P(project lands at rank r); the outlined cell is
    # the rank under the system's own weights.
    def rank_heatmaps(panels, row_labels, base_ranks)
      n = row_labels.size
      cell = 20
      label_w = label_margin(row_labels, 11)
      gap = 50
      top = 64
      panel_w = n * cell
      width = [ label_w + panels.size * panel_w + (panels.size - 1) * gap + 30,
                label_w + panels.map { |p| text_width(p[:title]) }.sum + gap + 30 ].max.round
      height = top + n * cell + 96
      svg = Canvas.new(width, height)

      panel_step = [ panel_w + gap, text_width(panels.first[:title]) + gap ].max
      panels.each_with_index do |panel, k|
        left = label_w + k * panel_step
        svg.text(left, 22, panel[:title], size: 12, fill: INK[:primary], weight: 600)
        n.times do |c|
          svg.text(left + c * cell + cell / 2.0, top - 8, (c + 1).to_s, size: 9, fill: INK[:muted], anchor: "middle") if c.zero? || ((c + 1) % 5).zero? || c == n - 1
        end
        svg.text(left + panel_w / 2.0, top - 26, "Місце в рейтингу (1 — найкраще)", size: 11, fill: INK[:secondary], anchor: "middle")
        panel[:matrix].each_with_index do |row, i|
          y = top + i * cell
          svg.text(left - 8, y + cell / 2.0 + 4, row_labels[i], size: 11, fill: INK[:primary], anchor: "end") if k.zero?
          row.each_with_index do |p, c|
            x = left + c * cell
            fill = p.zero? ? SURFACE : ramp(p)
            svg.rect(x, y, cell, cell, fill: fill, stroke: GRID, stroke_width: 0.5,
                     title: "#{row_labels[i]}: місце #{c + 1} — #{fmt(p * 100)}%")
            next unless p >= 0.25
            svg.text(x + cell / 2.0, y + cell / 2.0 + 3.5, (p * 100).round.to_s, size: 8,
                     fill: p >= 0.45 ? SURFACE : INK[:primary], anchor: "middle")
          end
          b = base_ranks[i] - 1
          svg.rect(left + b * cell, y, cell, cell, fill: "none", stroke: INK[:primary], stroke_width: 1.5)
        end
      end

      ly = top + n * cell + 30
      lx = label_w
      steps = 10
      steps.times do |s|
        p = (s + 0.5) / steps
        svg.rect(lx + s * 18, ly, 18, 10, fill: ramp(p))
      end
      svg.text(lx, ly + 24, "0 %", size: 10, fill: INK[:muted])
      svg.text(lx + steps * 18, ly + 24, "100 %", size: 10, fill: INK[:muted], anchor: "end")
      svg.text(lx + steps * 18 + 16, ly + 9, "Імовірність зайняти місце; у клітинках — % (для значень від 25 %)", size: 11, fill: INK[:secondary])
      svg.rect(lx + steps * 18 + 16, ly + 16, 12, 12, fill: "none", stroke: INK[:primary], stroke_width: 1.5)
      svg.text(lx + steps * 18 + 34, ly + 26, "місце за базовими вагами системи", size: 11, fill: INK[:secondary])
      svg.to_s
    end

    def ramp(p)
      idx = (p.clamp(0, 1) * (SEQUENTIAL.size - 1)).round
      SEQUENTIAL[idx]
    end

    # One row per project; up to three series with distinct marker shapes and
    # a hairline between the lowest and highest value of the row.
    # Each series sits on its own sub-line of the row, so equal values never
    # hide one another.
    def dot_rows(rows, series, x_label:, domain: [ 0, 100 ], ticks: [ 0, 20, 40, 60, 80, 100 ])
      left = label_margin(rows.map { |r| r[:label] }, 11)
      row_h = 30
      offsets = [ -7, 0, 7 ]
      right = left + 600
      width = (right + 30).round
      top = 48
      bottom = top + rows.size * row_h
      height = bottom + 56
      svg = Canvas.new(width, height)

      legend(svg, left, 22, series.each_with_index.map { |s, k| { label: s[:label], color: SERIES[k], shape: SHAPES[k] } })
      x_axis(svg, left, right, bottom, top, domain, ticks, label: x_label)
      rows.each_with_index do |row, i|
        cy = top + row_h * i + row_h / 2.0
        svg.text(left - 12, cy + 4, row[:label], size: 11, fill: INK[:primary], anchor: "end")
        values = row[:values]
        svg.line(scale(values.min, domain, [ left, right ]), cy, scale(values.max, domain, [ left, right ]), cy, stroke: AXIS)
        values.each_with_index do |v, k|
          svg.marker(SHAPES[k], scale(v, domain, [ left, right ]), cy + offsets[k], size: 4, fill: SERIES[k],
                     title: "#{row[:label]} — #{series[k][:label]}: #{fmt(v)}")
        end
      end
      svg.to_s
    end
    def correlation_heatmaps(panels, labels)
      cell = 46
      n = labels.size
      label_w = label_margin(labels, 11)
      gap = 40
      top = 60
      panel_w = n * cell
      width = (label_w + panels.size * panel_w + (panels.size - 1) * gap + 20).round
      height = top + n * cell + 70
      svg = Canvas.new(width, height)

      panels.each_with_index do |panel, k|
        left = label_w + k * (panel_w + gap)
        svg.text(left, 20, panel[:title], size: 12, fill: INK[:primary], weight: 600)
        labels.each_with_index do |l, c|
          svg.text(left + c * cell + cell / 2.0, top - 8, l, size: 10, fill: INK[:secondary], anchor: "middle")
        end
        panel[:matrix].each_with_index do |row, i|
          y = top + i * cell
          svg.text(left - 8, y + cell / 2.0 + 4, labels[i], size: 11, fill: INK[:primary], anchor: "end") if k.zero?
          row.each_with_index do |v, c|
            x = left + c * cell
            if v.nil? || (v.is_a?(Float) && v.nan?)
              svg.rect(x, y, cell, cell, fill: SURFACE, stroke: GRID, stroke_width: 0.5)
              next
            end
            svg.rect(x, y, cell, cell, fill: diverging(v), stroke: GRID, stroke_width: 0.5, title: "#{labels[i]} – #{labels[c]}: #{fmt(v, 2)}")
            svg.text(x + cell / 2.0, y + cell / 2.0 + 4, fmt(v, 2), size: 10, fill: v.abs >= 0.6 ? SURFACE : INK[:primary], anchor: "middle")
          end
        end
      end

      ly = top + n * cell + 28
      lx = label_w
      steps = 11
      steps.times do |s|
        v = -1 + 2.0 * s / (steps - 1)
        svg.rect(lx + s * 22, ly, 22, 10, fill: diverging(v))
      end
      svg.text(lx, ly + 24, "−1", size: 10, fill: INK[:muted])
      svg.text(lx + steps * 11, ly + 24, "0", size: 10, fill: INK[:muted], anchor: "middle")
      svg.text(lx + steps * 22, ly + 24, "+1", size: 10, fill: INK[:muted], anchor: "end")
      svg.text(lx + steps * 22 + 16, ly + 9, "Коефіцієнт кореляції Спірмена", size: 11, fill: INK[:secondary])
      svg.to_s
    end

    def diverging(v)
      negative = %w[#fbe3d8 #f6c3ab #f0a07e #e97f55 #eb6834 #c9521f]
      x = v.to_f.clamp(-1, 1)
      return "#f4f3ef" if x.abs < 0.1
      palette = x.positive? ? SEQUENTIAL : negative
      palette[((x.abs - 0.1) / 0.9 * (palette.size - 1)).round]
    end

    def signed_bars(categories, values, x_label:, domain: [ -1, 1 ], ticks: [ -1.0, -0.5, 0, 0.5, 1.0 ])
      left = label_margin(categories)
      right = left + 520
      width = (right + 60).round
      row_h = 34
      top = 20
      bottom = top + categories.size * row_h
      height = bottom + 50
      svg = Canvas.new(width, height)
      x_axis(svg, left, right, bottom, top, domain, ticks, label: x_label)
      zero = scale(0, domain, [ left, right ])
      categories.each_with_index do |cat, i|
        y = top + row_h * i + 9
        v = values[i].to_f
        x = scale(v, domain, [ left, right ])
        svg.text(left - 14, y + 12, cat, size: 12, fill: INK[:primary], anchor: "end")
        svg.rect([ zero, x ].min, y, (x - zero).abs, 16, fill: SERIES[0], rx: 2, title: "#{cat}: #{fmt(v, 2)}")
        svg.text(v >= 0 ? x + 6 : x - 6, y + 12, fmt(v, 2), size: 11, fill: INK[:secondary], anchor: v >= 0 ? "start" : "end")
      end
      svg.line(zero, top, zero, bottom, stroke: AXIS)
      svg.to_s
    end
  end
end
