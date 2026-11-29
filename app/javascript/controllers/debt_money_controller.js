import { Controller } from "@hotwired/stimulus"

const STORAGE_KEY = "solidaudit.hourlyRate"
const formatter = new Intl.NumberFormat("en-US", {
  style: "currency",
  currency: "USD",
  maximumFractionDigits: 0
})

export default class extends Controller {
  static targets = ["rate", "cost"]
  static values = { hours: Number }

  connect() {
    const stored = parseFloat(this.readStoredRate())
    if (!Number.isNaN(stored) && stored > 0 && this.hasRateTarget) {
      this.rateTarget.value = stored
    }
    this.update()
  }

  readStoredRate() {
    try {
      return window.localStorage.getItem(STORAGE_KEY)
    } catch {
      return null
    }
  }

  storeRate(rate) {
    try {
      window.localStorage.setItem(STORAGE_KEY, rate.toString())
    } catch {
    }
  }

  update() {
    if (!this.hasRateTarget || !this.hasCostTarget) return
    const rate = Math.max(0, parseFloat(this.rateTarget.value) || 0)
    const hours = this.hasHoursValue ? this.hoursValue : 0
    const cost = rate * hours
    this.costTarget.textContent = formatter.format(cost)
    if (rate > 0) this.storeRate(rate)
  }
}
