import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const FINISHED = ["completed", "failed"]

export default class extends Controller {
  static values = { url: String, interval: { type: Number, default: 4000 } }

  connect() {
    this.timer = setInterval(() => this.check(), this.intervalValue)
  }

  disconnect() {
    clearInterval(this.timer)
  }

  async check() {
    try {
      const response = await fetch(this.urlValue, { headers: { Accept: "application/json" } })
      if (!response.ok) return

      const { status } = await response.json()
      if (FINISHED.includes(status)) {
        clearInterval(this.timer)
        Turbo.visit(window.location.href, { action: "replace" })
      }
    } catch {
    }
  }
}
