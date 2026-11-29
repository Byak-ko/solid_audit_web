import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["tab", "pane", "kindInput", "urlInput", "fileInput"]

  connect() {
    this.activate("git")
  }

  select(event) {
    const kind = event.currentTarget.dataset.kind
    this.activate(kind)
  }

  activate(kind) {
    this.tabTargets.forEach((tab) => {
      const isActive = tab.dataset.kind === kind
      tab.classList.toggle("source-tab--active", isActive)
      tab.setAttribute("aria-selected", isActive ? "true" : "false")
    })

    this.paneTargets.forEach((pane) => {
      const isActive = pane.dataset.kind === kind
      pane.classList.toggle("source-pane--hidden", !isActive)
    })

    if (this.hasKindInputTarget) {
      this.kindInputTarget.value = kind
    }

    if (this.hasUrlInputTarget) {
      this.urlInputTarget.required = kind === "git"
    }

    if (this.hasFileInputTarget) {
      this.fileInputTarget.required = kind === "zip"
    }
  }
}
