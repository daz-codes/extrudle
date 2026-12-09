import { Controller } from "@hotwired/stimulus"

// A <details> that opens a small panel (e.g. "Add a block" on the planner):
// it closes after its form saves, on Esc, and on a click outside it.
export default class extends Controller {
  connect() {
    this.onClick = (event) => { if (!this.element.contains(event.target)) this.close() }
    document.addEventListener("click", this.onClick)
  }

  disconnect() {
    document.removeEventListener("click", this.onClick)
  }

  saved(event) {
    if (event.detail.success) this.close()
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.close()
  }

  close() {
    this.element.open = false
  }
}
