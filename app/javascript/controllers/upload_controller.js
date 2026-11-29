import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["zone", "input", "text", "error"]
  static values = { maxBytes: Number }

  openPicker(event) {
    if (event.target === this.inputTarget) return
    event.preventDefault()
    this.inputTarget.click()
  }

  dragover(event) {
    event.preventDefault()
    this.zoneTarget.classList.add("upload-dropzone--active")
  }

  dragleave(event) {
    event.preventDefault()
    this.zoneTarget.classList.remove("upload-dropzone--active")
  }

  drop(event) {
    event.preventDefault()
    this.zoneTarget.classList.remove("upload-dropzone--active")
    const files = event.dataTransfer && event.dataTransfer.files
    if (!files || files.length === 0) return

    const dt = new DataTransfer()
    dt.items.add(files[0])
    this.inputTarget.files = dt.files
    this.handleFile(files[0])
  }

  fileSelected() {
    const file = this.inputTarget.files && this.inputTarget.files[0]
    if (!file) return
    this.handleFile(file)
  }

  handleFile(file) {
    this.clearError()

    if (!file.name.toLowerCase().endsWith(".zip")) {
      this.showError("Only .zip archives are supported.")
      this.inputTarget.value = ""
      return
    }

    if (this.hasMaxBytesValue && file.size > this.maxBytesValue) {
      const mb = (file.size / 1024 / 1024).toFixed(1)
      const limit = Math.round(this.maxBytesValue / 1024 / 1024)
      this.showError(`File is ${mb} MB — maximum allowed is ${limit} MB.`)
      this.inputTarget.value = ""
      return
    }

    const sizeMb = (file.size / 1024 / 1024).toFixed(1)
    this.textTarget.innerHTML = `<strong>${this.escape(file.name)}</strong> selected — ${sizeMb} MB`
    this.zoneTarget.classList.add("upload-dropzone--filled")
  }

  showError(message) {
    if (!this.hasErrorTarget) return
    this.errorTarget.textContent = message
    this.errorTarget.classList.remove("upload-error--hidden")
  }

  clearError() {
    if (!this.hasErrorTarget) return
    this.errorTarget.textContent = ""
    this.errorTarget.classList.add("upload-error--hidden")
  }

  escape(value) {
    const div = document.createElement("div")
    div.textContent = value
    return div.innerHTML
  }
}
