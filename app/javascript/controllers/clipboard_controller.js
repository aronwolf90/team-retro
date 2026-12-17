import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { text: String }

  disconnect() { clearTimeout(this.timeout) }

  async copy() {
    await navigator.clipboard.writeText(this.textValue)
    this.label ??= this.element.textContent
    this.element.textContent = "✓"
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => { this.element.textContent = this.label }, 1500)
  }
}
