import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["tab", "panel"]

  connect() {
    const hash = location.hash.replace(/^#/, "")
    const target = hash && this.tabTargets.find(t => t.dataset.tabsValue === hash)
    // Use double rAF so all child controllers (Chart.js) have time to initialize
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        this._activate(target || this.tabTargets[0])
      })
    })
  }

  switch(event) {
    event.preventDefault()
    this._activate(event.currentTarget)
  }

  navigate(event) {
    const keys = { ArrowRight: 1, ArrowLeft: -1, Home: "first", End: "last" }
    const step = keys[event.key]
    if (step === undefined) return

    event.preventDefault()
    const tabs = this.tabTargets
    const current = tabs.indexOf(event.currentTarget)
    let next
    if (step === "first") next = tabs[0]
    else if (step === "last") next = tabs[tabs.length - 1]
    else next = tabs[(current + step + tabs.length) % tabs.length]

    this._activate(next)
    next.focus()
  }

  _activate(tab) {
    if (!tab) return
    const value = tab.dataset.tabsValue

    this.tabTargets.forEach(t => {
      const active = t === tab
      t.classList.toggle("tabs-tab--active", active)
      t.setAttribute("aria-selected", String(active))
      t.tabIndex = active ? 0 : -1
    })

    this.panelTargets.forEach(p => {
      p.classList.toggle("hidden", p.dataset.tabsPanelValue !== value)
    })

    history.replaceState(history.state, "", `#${value}`)

    // Resize all charts in the newly visible panel so they re-render at correct size
    requestAnimationFrame(() => {
      const activePanel = this.panelTargets.find(p => p.dataset.tabsPanelValue === value)
      if (!activePanel) return
      activePanel.querySelectorAll("[data-controller~='chart']").forEach(el => {
        const ctrl = this.application.getControllerForElementAndIdentifier(el, "chart")
        ctrl?._chart?.resize()
      })
    })
  }
}
