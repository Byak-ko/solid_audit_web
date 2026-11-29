import { Controller } from "@hotwired/stimulus"

// Chart palette mirrors the CSS design tokens in app/assets/tailwind/application.css.
const C = {
  petrol:      "#14536f",
  petrolMid:   "#4a8aa8",
  petrolLight: "#b4d2e0",
  moss:        "#4a7c4e",
  olive:       "#7d8d36",
  ochre:       "#a37b16",
  clay:        "#c2632a",
  brick:       "#c04436",
  ink:         "#1b1917",
  text:        "#5e5750",
  muted:       "#7d756a",
  grid:        "#dfdad2",
  gridStrong:  "#c6bfb4",
  surface:     "#ffffff"
}

// One colour per SOLID principle, matching the rails on the principle cards.
const PRINCIPLE_COLORS = {
  SRP: C.petrol,
  OCP: C.moss,
  LSP: C.olive,
  ISP: C.ochre,
  DIP: C.clay
}

const CATEGORICAL = [C.petrol, C.moss, C.olive, C.ochre, C.clay, C.petrolMid]

const FONT = '"IBM Plex Sans", ui-sans-serif, system-ui, sans-serif'

// Series-specific copy for the dashboard trend lines.
const SERIES = {
  uqi: { label: "Quality index", suffix: "", max: 100 },
  tdr: { label: "Debt ratio", suffix: "%", max: undefined }
}

export default class extends Controller {
  static targets = ["canvas"]
  static values = { type: String, data: String, series: String }

  connect() {
    if (typeof Chart === "undefined") return
    this.applyDefaults()

    const data = JSON.parse(this.dataValue)
    const ctx = this.canvasTarget.getContext("2d")

    switch (this.typeValue) {
      case "pie":          this._chart = this.renderPie(ctx, data);           break
      case "bar":          this._chart = this.renderBar(ctx, data);           break
      case "line":         this._chart = this.renderLine(ctx, data);          break
      case "radar":        this._chart = this.renderRadar(ctx, data);         break
      case "scatter":      this._chart = this.renderScatter(ctx, data);       break
      case "contribution": this._chart = this.renderContribution(ctx, data);  break
      case "spec":         this._chart = this.renderSpec(ctx, data);          break
    }
  }

  disconnect() {
    this._chart?.destroy()
    this._chart = null
  }

  applyDefaults() {
    if (Chart.__solidAuditDefaults) return
    Chart.__solidAuditDefaults = true

    Chart.defaults.font.family = FONT
    Chart.defaults.font.size = 12
    Chart.defaults.color = C.text
    Chart.defaults.borderColor = C.grid
    Chart.defaults.plugins.legend.labels.boxWidth = 10
    Chart.defaults.plugins.legend.labels.boxHeight = 10
    Chart.defaults.plugins.legend.labels.usePointStyle = true
    Chart.defaults.plugins.legend.labels.padding = 14
    Chart.defaults.plugins.tooltip.backgroundColor = C.ink
    Chart.defaults.plugins.tooltip.titleFont = { family: FONT, weight: "600", size: 12 }
    Chart.defaults.plugins.tooltip.bodyFont = { family: FONT, size: 12 }
    Chart.defaults.plugins.tooltip.padding = 10
    Chart.defaults.plugins.tooltip.cornerRadius = 6
    Chart.defaults.plugins.tooltip.displayColors = false

    // The print report must be complete the moment the print dialog opens.
    if (document.body.classList.contains("report-page")) Chart.defaults.animation = false
  }

  // Shared axis styling: hairline horizontal grid, no vertical grid, quiet ticks.
  axes({ yMax, ySuffix = "" } = {}) {
    return {
      x: {
        grid: { display: false },
        border: { color: C.grid },
        ticks: { color: C.muted, font: { size: 11 } }
      },
      y: {
        beginAtZero: true,
        max: yMax,
        grid: { color: C.grid, drawTicks: false },
        border: { display: false },
        ticks: {
          color: C.muted,
          font: { size: 11 },
          padding: 8,
          callback: (v) => `${v}${ySuffix}`
        }
      }
    }
  }

  renderContribution(ctx, data) {
    const segments = data.segments || []

    const datasets = segments.map((seg, i) => ({
      label: seg.label,
      data: [seg.contribution],
      backgroundColor: CATEGORICAL[i % CATEGORICAL.length],
      borderColor: C.surface,
      borderWidth: 1,
      barThickness: 34
    }))

    return new Chart(ctx, {
      type: "bar",
      data: { labels: ["Quality index"], datasets },
      options: {
        indexAxis: "y",
        responsive: true,
        aspectRatio: window.innerWidth < 640 ? 1.5 : 6,
        layout: { padding: { top: 4 } },
        plugins: {
          legend: { position: "bottom" },
          tooltip: {
            displayColors: true,
            callbacks: {
              label: (c) => {
                const seg = segments[c.datasetIndex] || {}
                return `${seg.label}: ${seg.contribution} pts (${seg.raw}/100 × ${seg.weight})`
              }
            }
          }
        },
        scales: {
          x: {
            stacked: true,
            beginAtZero: true,
            max: 100,
            grid: { color: C.grid, drawTicks: false },
            border: { display: false },
            ticks: { stepSize: 20, color: C.muted, font: { size: 11 } }
          },
          y: {
            stacked: true,
            grid: { display: false },
            border: { display: false },
            ticks: { display: false }
          }
        }
      }
    })
  }

  renderPie(ctx, data) {
    const labels = Object.keys(data).map((k) => k.toUpperCase())
    const values = Object.values(data)

    return new Chart(ctx, {
      type: "doughnut",
      data: {
        labels,
        datasets: [{
          data: values,
          backgroundColor: labels.map((l, i) => PRINCIPLE_COLORS[l] || CATEGORICAL[i % CATEGORICAL.length]),
          borderColor: C.surface,
          borderWidth: 2,
          hoverOffset: 6
        }]
      },
      options: {
        responsive: true,
        cutout: "58%",
        plugins: {
          legend: { position: "bottom" },
          tooltip: {
            displayColors: true,
            callbacks: {
              label: (c) => {
                const total = c.dataset.data.reduce((a, b) => a + b, 0) || 1
                return `${c.label}: ${c.parsed} (${Math.round((c.parsed / total) * 100)}%)`
              }
            }
          }
        }
      }
    })
  }

  renderBar(ctx, data) {
    return new Chart(ctx, {
      type: "bar",
      data: {
        labels: data.map((d) => d.label),
        datasets: [{
          label: "Remediation",
          data: data.map((d) => d.value),
          backgroundColor: C.petrol,
          hoverBackgroundColor: C.petrolMid,
          borderRadius: 3,
          barThickness: 14
        }]
      },
      options: {
        indexAxis: "y",
        responsive: true,
        plugins: {
          legend: { display: false },
          tooltip: { callbacks: { label: (c) => `${c.parsed.x} hrs to fix` } }
        },
        scales: {
          x: {
            beginAtZero: true,
            grid: { color: C.grid, drawTicks: false },
            border: { display: false },
            ticks: { color: C.muted, font: { size: 11 }, callback: (v) => `${v} h` }
          },
          y: {
            grid: { display: false },
            border: { color: C.grid },
            ticks: { color: C.text, font: { size: 11, family: '"IBM Plex Mono", monospace' } }
          }
        }
      }
    })
  }

  renderRadar(ctx, data) {
    return new Chart(ctx, {
      type: "radar",
      data: {
        labels: data.labels || [],
        datasets: [{
          label: "Quality score",
          data: data.values || [],
          backgroundColor: "rgba(20, 83, 111, 0.12)",
          borderColor: C.petrol,
          borderWidth: 2,
          pointBackgroundColor: C.petrol,
          pointBorderColor: C.surface,
          pointBorderWidth: 2,
          pointRadius: 4,
          pointHoverRadius: 6
        }]
      },
      options: {
        responsive: true,
        plugins: { legend: { display: false } },
        scales: {
          r: {
            min: 0,
            max: 100,
            ticks: {
              stepSize: 25,
              color: C.muted,
              backdropColor: "transparent",
              font: { size: 10 }
            },
            pointLabels: { font: { size: 11, weight: "500" }, color: C.text },
            grid: { color: C.grid },
            angleLines: { color: C.grid }
          }
        }
      }
    })
  }

  renderScatter(ctx, data) {
    const points = data.points || []
    const quickWins = points.filter((p) => p.quick_win)
    const standard = points.filter((p) => !p.quick_win)
    const yLabel = data.y_axis_label || "Quality improvement"
    const yUnit = data.y_unit || ""
    const effortThreshold = data.effort_threshold ?? 2
    const pointsThreshold = data.points_threshold ?? 3

    // Pad the axes so dots sitting near the median don't graze the gridline. The
    // median-derived thresholds should land roughly mid-chart, which only
    // happens when max ≥ 2× threshold.
    const yMax = Math.max(points.reduce((m, p) => Math.max(m, p.y), 0) * 1.15, pointsThreshold * 2, 1)
    const xMax = Math.max(points.reduce((m, p) => Math.max(m, p.x), 0) * 1.15, effortThreshold * 2, 1)

    const quadrantPlugin = {
      id: "scatterQuadrants",
      beforeDatasetsDraw(chart) {
        const { ctx: c, chartArea, scales } = chart
        if (!chartArea) return
        const xMid = scales.x.getPixelForValue(effortThreshold)
        const yMid = scales.y.getPixelForValue(pointsThreshold)
        c.save()
        c.fillStyle = "rgba(74, 124, 78, 0.09)"
        c.fillRect(chartArea.left, chartArea.top, xMid - chartArea.left, yMid - chartArea.top)
        c.strokeStyle = C.gridStrong
        c.lineWidth = 1
        c.setLineDash([4, 4])
        c.beginPath()
        c.moveTo(xMid, chartArea.top)
        c.lineTo(xMid, chartArea.bottom)
        c.moveTo(chartArea.left, yMid)
        c.lineTo(chartArea.right, yMid)
        c.stroke()
        c.setLineDash([])
        c.fillStyle = C.moss
        c.font = `600 11px ${FONT}`
        c.fillText("Quick wins", chartArea.left + 10, chartArea.top + 18)
        c.restore()
      }
    }

    return new Chart(ctx, {
      type: "scatter",
      data: {
        datasets: [
          {
            label: "Quick wins",
            data: quickWins.map((p) => ({ x: p.x, y: p.y, label: p.label })),
            backgroundColor: C.moss,
            borderColor: C.surface,
            borderWidth: 1.5,
            pointRadius: 7,
            pointHoverRadius: 9
          },
          {
            label: "Other actions",
            data: standard.map((p) => ({ x: p.x, y: p.y, label: p.label })),
            backgroundColor: C.petrol,
            borderColor: C.surface,
            borderWidth: 1.5,
            pointRadius: 6,
            pointHoverRadius: 8
          }
        ]
      },
      options: {
        responsive: true,
        plugins: {
          legend: { position: "bottom" },
          tooltip: {
            displayColors: true,
            callbacks: {
              title: (items) => items[0]?.raw?.label || "",
              label: (c) => `${c.raw.x} hrs of work · removes ${c.raw.y}${yUnit}`
            }
          }
        },
        scales: {
          x: {
            title: { display: true, text: "Fix effort (hours)", color: C.muted, font: { size: 11 } },
            beginAtZero: true,
            suggestedMax: xMax,
            grid: { display: false },
            border: { color: C.grid },
            ticks: { color: C.muted, font: { size: 11 } }
          },
          y: {
            title: { display: true, text: yLabel, color: C.muted, font: { size: 11 } },
            beginAtZero: true,
            suggestedMax: yMax,
            grid: { color: C.grid, drawTicks: false },
            border: { display: false },
            ticks: { color: C.muted, font: { size: 11 }, padding: 8, callback: (v) => `${v}${yUnit}` }
          }
        }
      },
      plugins: [quadrantPlugin]
    })
  }

  renderLine(ctx, data) {
    const series = SERIES[this.hasSeriesValue ? this.seriesValue : ""] || SERIES.tdr

    return new Chart(ctx, {
      type: "line",
      data: {
        labels: data.map((d) => d.label),
        datasets: [{
          label: series.label,
          data: data.map((d) => d.value),
          borderColor: C.petrol,
          backgroundColor: "rgba(20, 83, 111, 0.07)",
          borderWidth: 2,
          fill: true,
          tension: 0.25,
          pointBackgroundColor: C.surface,
          pointBorderColor: C.petrol,
          pointBorderWidth: 2,
          pointRadius: 4,
          pointHoverRadius: 6
        }]
      },
      options: {
        responsive: true,
        plugins: {
          legend: { display: false },
          tooltip: { callbacks: { label: (c) => `${series.label}: ${c.parsed.y}${series.suffix}` } }
        },
        scales: {
          ...this.axes({ yMax: series.max, ySuffix: series.suffix }),
          x: {
            grid: { display: false },
            border: { color: C.grid },
            ticks: { color: C.muted, font: { size: 10 }, maxRotation: 0, autoSkip: true }
          }
        }
      }
    })
  }

  renderSpec(ctx, spec) {
    const o = spec.options || {}
    const suffix = o.suffix || ""
    const horizontal = o.indexAxis === "y"
    const colorOf = (name) => C[name] || C.petrol

    const datasets = spec.datasets.map((ds) => {
      const color = colorOf(ds.color)
      const base = { label: ds.label, data: ds.data }
      if (spec.type === "line") {
        return { ...base, borderColor: color, backgroundColor: color, borderWidth: 2, tension: 0,
                 pointRadius: 3, pointHoverRadius: 5, pointBackgroundColor: C.surface,
                 pointBorderColor: color, pointBorderWidth: 2 }
      }
      if (spec.type === "scatter") {
        return { ...base, backgroundColor: color, borderColor: C.surface, borderWidth: 1, pointRadius: 5, pointHoverRadius: 7 }
      }
      return { ...base, backgroundColor: color, borderRadius: 3, borderSkipped: false, barPercentage: 0.85, categoryPercentage: 0.75 }
    })

    const title = (text) => text ? { display: true, text, color: C.muted, font: { size: 11 } } : undefined
    const valueAxis = {
      min: horizontal ? o.xMin : o.yMin,
      max: horizontal ? o.xMax : o.yMax,
      beginAtZero: o.xMin === undefined && o.yMin === undefined,
      grid: { color: C.grid, drawTicks: false },
      border: { display: false },
      ticks: { color: C.muted, font: { size: 11 }, padding: 6, callback: (v) => `${v}${suffix}` },
      title: title(horizontal ? o.xTitle : o.yTitle)
    }
    const categoryAxis = {
      grid: { display: false },
      border: { color: C.grid },
      ticks: { color: C.text, font: { size: 11 }, autoSkip: false },
      title: title(horizontal ? o.yTitle : o.xTitle)
    }

    let scales = horizontal ? { x: valueAxis, y: categoryAxis } : { x: categoryAxis, y: valueAxis }
    if (spec.type === "scatter") {
      scales = {
        x: { ...valueAxis, min: o.xMin, max: o.xMax, beginAtZero: false, title: title(o.xTitle) },
        y: {
          type: "linear", reverse: true, min: -0.5, max: spec.labels.length - 0.5,
          grid: { display: false }, border: { color: C.grid },
          afterBuildTicks: (axis) => { axis.ticks = spec.labels.map((_, i) => ({ value: i })) },
          ticks: { color: C.text, font: { size: 11 }, callback: (v) => spec.labels[v] ?? "" }
        }
      }
    }

    const label = (c) => {
      const raw = c.raw
      if (Array.isArray(raw)) return `${c.dataset.label}: ${raw[0]}–${raw[1]}`
      if (raw && typeof raw === "object" && "label" in raw) return `${raw.label}: ${raw.x}`
      const v = horizontal ? c.parsed.x : c.parsed.y
      return `${c.dataset.label}: ${v}${suffix}`
    }

    return new Chart(ctx, {
      type: spec.type === "scatter" ? "scatter" : spec.type,
      data: { labels: spec.type === "scatter" ? undefined : spec.labels, datasets },
      options: {
        indexAxis: o.indexAxis || "x",
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          legend: { display: o.legend !== false, position: "bottom" },
          tooltip: { displayColors: true, callbacks: { label } }
        },
        scales
      }
    })
  }
}
