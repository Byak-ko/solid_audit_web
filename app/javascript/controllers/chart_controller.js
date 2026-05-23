import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["canvas"]
  static values = { type: String, data: String }

  connect() {
    const data = JSON.parse(this.dataValue)
    const ctx = this.canvasTarget.getContext("2d")

    switch (this.typeValue) {
      case "pie":
        this.renderPie(ctx, data)
        break
      case "bar":
        this.renderBar(ctx, data)
        break
      case "line":
        this.renderLine(ctx, data)
        break
    }
  }

  renderPie(ctx, data) {
    const labels = Object.keys(data).map(k => k.toUpperCase())
    const values = Object.values(data)
    const colors = ["#6366f1", "#3b82f6", "#8b5cf6", "#06b6d4", "#f43f5e"]

    new Chart(ctx, {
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

    new Chart(ctx, {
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

  renderLine(ctx, data) {
    const labels = data.map(d => d.label)
    const values = data.map(d => d.value)

    new Chart(ctx, {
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
