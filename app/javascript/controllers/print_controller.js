import { Controller } from "@hotwired/stimulus"

// Opens the browser's print dialog ("Save as PDF"). With auto: true it fires
// once the page — fonts and charts included — has finished rendering.
export default class extends Controller {
  static values = { auto: Boolean }

  connect() {
    if (!this.autoValue) return
    const ready = document.fonts ? document.fonts.ready : Promise.resolve()
    ready.then(() => setTimeout(() => window.print(), 300))
  }

  print() {
    window.print()
  }
}
