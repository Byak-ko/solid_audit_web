import { Controller } from "@hotwired/stimulus"

// Click a header button to sort the table body by that column; click again to
// reverse. Cells carry their raw value in data-sort so display formatting
// (rounding, units) never affects the order.
export default class extends Controller {
  static targets = ["body"]

  sort(event) {
    const button = event.currentTarget
    const column = Number(button.dataset.column)
    const numeric = button.dataset.type === "number"
    const descending = button.getAttribute("aria-sort") !== "descending"

    this.element.querySelectorAll("[data-action~='table-sort#sort']").forEach((b) => b.removeAttribute("aria-sort"))
    button.setAttribute("aria-sort", descending ? "descending" : "ascending")

    const rows = Array.from(this.bodyTarget.rows)
    const key = (row) => {
      const raw = row.cells[column]?.dataset.sort ?? ""
      return numeric ? parseFloat(raw) || 0 : raw.toLowerCase()
    }

    rows.sort((a, b) => {
      const ka = key(a)
      const kb = key(b)
      const order = ka < kb ? -1 : ka > kb ? 1 : 0
      return descending ? -order : order
    })
    this.bodyTarget.append(...rows)
  }
}
