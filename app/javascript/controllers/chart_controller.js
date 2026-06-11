import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["canvas"]
  static values = { type: String, data: String }

  connect() {
    const data = JSON.parse(this.dataValue)
    const ctx = this.canvasTarget.getContext("2d")

    switch (this.typeValue) {
      case "pie":          this._chart = this.renderPie(ctx, data);           break
      case "bar":          this._chart = this.renderBar(ctx, data);           break
      case "line":         this._chart = this.renderLine(ctx, data);          break
      case "radar":        this._chart = this.renderRadar(ctx, data);         break
      case "grouped-bar":  this._chart = this.renderGroupedBar(ctx, data);    break
      case "scatter":      this._chart = this.renderScatter(ctx, data);       break
      case "contribution": this._chart = this.renderContribution(ctx, data);  break
    }
  }

  disconnect() {
    this._chart?.destroy()
    this._chart = null
  }

  renderContribution(ctx, data) {
    const segments = data.segments || []
    const colors = ["#6366f1", "#8b5cf6", "#10b981", "#f43f5e", "#f59e0b"]

    const datasets = segments.map((seg, i) => ({
      label: seg.label,
      data: [seg.contribution],
      backgroundColor: colors[i % colors.length],
      borderWidth: 0,
      barThickness: 46
    }))

    return new Chart(ctx, {
      type: "bar",
      data: { labels: ["Unified Quality Index"], datasets },
      options: {
        indexAxis: "y",
        responsive: true,
        plugins: {
          legend: { position: "bottom", labels: { boxWidth: 12, font: { size: 11 } } },
          tooltip: {
            callbacks: {
              label: (c) => {
                const seg = segments[c.datasetIndex] || {}
                return `${seg.label}: ${seg.contribution} pts (${seg.raw}/100 × ${seg.weight})`
              }
            }
          }
        },
        scales: {
          x: { stacked: true, beginAtZero: true, max: 100, ticks: { stepSize: 20 } },
          y: { stacked: true }
        }
      }
    })
  }

  renderPie(ctx, data) {
    const labels = Object.keys(data).map(k => k.toUpperCase())
    const values = Object.values(data)
    const colors = ["#6366f1", "#3b82f6", "#8b5cf6", "#06b6d4", "#f43f5e"]

    return new Chart(ctx, {
      type: "pie",
      data: {
        labels: labels,
        datasets: [{
          data: values,
          backgroundColor: colors.slice(0, labels.length)
        }]
      },
      options: {
        responsive: true,
        plugins: {
          legend: { position: "bottom" }
        }
      }
    })
  }

  renderBar(ctx, data) {
    const labels = data.map(d => d.label)
    const values = data.map(d => d.value)

    return new Chart(ctx, {
      type: "bar",
      data: {
        labels: labels,
        datasets: [{
          label: "Debt Score",
          data: values,
          backgroundColor: "#6366f1"
        }]
      },
      options: {
        indexAxis: "y",
        responsive: true,
        plugins: {
          legend: { display: false }
        },
        scales: {
          x: { beginAtZero: true }
        }
      }
    })
  }

  renderRadar(ctx, data) {
    const labels = data.labels || []
    const values = data.values || []

    return new Chart(ctx, {
      type: "radar",
      data: {
        labels: labels,
        datasets: [{
          label: "Quality score",
          data: values,
          backgroundColor: "rgba(99, 102, 241, 0.2)",
          borderColor: "#6366f1",
          pointBackgroundColor: "#6366f1",
          pointBorderColor: "#fff",
          pointHoverBackgroundColor: "#fff",
          pointHoverBorderColor: "#6366f1"
        }]
      },
      options: {
        responsive: true,
        plugins: {
          legend: { display: false }
        },
        scales: {
          r: {
            min: 0,
            max: 100,
            ticks: { stepSize: 20, color: "#6b7280" },
            pointLabels: { font: { size: 12, weight: "600" }, color: "#374151" },
            grid: { color: "rgba(107, 114, 128, 0.2)" },
            angleLines: { color: "rgba(107, 114, 128, 0.2)" }
          }
        }
      }
    })
  }

  renderGroupedBar(ctx, data) {
    const labels = data.labels || []
    const datasets = (data.datasets || []).map((ds, i) => ({
      label: ds.label,
      data: ds.data,
      backgroundColor: ds.backgroundColor || ["#6366f1", "#3b82f6", "#10b981", "#f59e0b", "#8b5cf6"][i % 5]
    }))

    return new Chart(ctx, {
      type: "bar",
      data: { labels: labels, datasets: datasets },
      options: {
        responsive: true,
        plugins: {
          legend: { display: datasets.length > 1, position: "bottom" },
          tooltip: {
            callbacks: {
              label: (ctx) => `${ctx.dataset.label || ""}: ${ctx.parsed.y}`.trim()
            }
          }
        },
        scales: {
          y: { beginAtZero: true, max: 100, ticks: { stepSize: 20 } }
        }
      }
    })
  }

  renderScatter(ctx, data) {
    const points = data.points || []
    const quickWins = points.filter(p => p.quick_win)
    const standard  = points.filter(p => !p.quick_win)
    const yLabel = data.y_axis_label || "Quality improvement"
    const yUnit  = data.y_unit || ""
    const effortThreshold = data.effort_threshold ?? 2
    const pointsThreshold = data.points_threshold ?? 3

    // Pad axes so dots sitting near the median don't graze the gridline. We
    // want the median-derived thresholds to land roughly mid-chart, which only
    // happens when max ≥ 2× threshold.
    const yMaxFromPoints = points.reduce((m, p) => Math.max(m, p.y), 0)
    const xMaxFromPoints = points.reduce((m, p) => Math.max(m, p.x), 0)
    const yMax = Math.max(yMaxFromPoints * 1.15, pointsThreshold * 2, 1)
    const xMax = Math.max(xMaxFromPoints * 1.15, effortThreshold * 2, 1)

    const quadrantPlugin = {
      id: "scatterQuadrants",
      beforeDraw(chart) {
        const { ctx: c, chartArea, scales } = chart
        if (!chartArea) return
        const xMid = scales.x.getPixelForValue(effortThreshold)
        const yMid = scales.y.getPixelForValue(pointsThreshold)
        c.save()
        c.fillStyle = "rgba(16, 185, 129, 0.06)"
        c.fillRect(chartArea.left, chartArea.top, xMid - chartArea.left, yMid - chartArea.top)
        c.strokeStyle = "rgba(107, 114, 128, 0.35)"
        c.setLineDash([4, 4])
        c.beginPath()
        c.moveTo(xMid, chartArea.top)
        c.lineTo(xMid, chartArea.bottom)
        c.moveTo(chartArea.left, yMid)
        c.lineTo(chartArea.right, yMid)
        c.stroke()
        c.fillStyle = "rgba(16, 185, 129, 0.85)"
        c.font = "600 11px sans-serif"
        c.fillText("Quick wins", chartArea.left + 8, chartArea.top + 16)
        c.restore()
      }
    }

    return new Chart(ctx, {
      type: "scatter",
      data: {
        datasets: [
          {
            label: "Quick wins",
            data: quickWins.map(p => ({ x: p.x, y: p.y, label: p.label })),
            backgroundColor: "#10b981",
            borderColor: "#047857",
            pointRadius: 7,
            pointHoverRadius: 9
          },
          {
            label: "Other actions",
            data: standard.map(p => ({ x: p.x, y: p.y, label: p.label })),
            backgroundColor: "#6366f1",
            borderColor: "#4338ca",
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
            callbacks: {
              label: (ctx) => {
                const raw = ctx.raw || {}
                return `${raw.label || ""} — effort ${raw.x}h, ${raw.y}${yUnit}`
              }
            }
          }
        },
        scales: {
          x: {
            title: { display: true, text: "Fix effort (hours)" },
            beginAtZero: true,
            suggestedMax: xMax
          },
          y: {
            title: { display: true, text: yLabel },
            beginAtZero: true,
            suggestedMax: yMax,
            ticks: {
              callback: (value) => `${value}${yUnit}`
            }
          }
        }
      },
      plugins: [quadrantPlugin]
    })
  }

  renderLine(ctx, data) {
    const labels = data.map(d => d.label)
    const values = data.map(d => d.value)

    return new Chart(ctx, {
      type: "line",
      data: {
        labels: labels,
        datasets: [{
          label: "TDR%",
          data: values,
          borderColor: "#6366f1",
          backgroundColor: "rgba(99, 102, 241, 0.1)",
          fill: true,
          tension: 0.3
        }]
      },
      options: {
        responsive: true,
        plugins: {
          legend: { display: false }
        },
        scales: {
          y: { beginAtZero: true }
        }
      }
    })
  }
}
