import { Controller } from "@hotwired/stimulus"

// Filters the violation list down to the severities the reader cares about.
// Groups that end up with nothing visible are hidden along with their header,
// so the page never shows an empty accordion.
export default class extends Controller {
  static targets = ["chip", "row", "group"]

  apply(event) {
    const chip = event.currentTarget
    const allowed = (chip.dataset.severities || "").split(" ").filter(Boolean)

    this.chipTargets.forEach((c) => {
      c.classList.toggle("source-tab--active", c === chip)
      c.setAttribute("aria-pressed", String(c === chip))
    })

    this.rowTargets.forEach((row) => {
      const visible = allowed.includes(row.dataset.severity)
      row.classList.toggle("hidden", !visible)
    })

    this.groupTargets.forEach((group) => {
      const hasVisible = group.querySelectorAll("[data-severity]:not(.hidden)").length > 0
      group.classList.toggle("hidden", !hasVisible)
      if (hasVisible) group.open = true
    })
  }
}
