import { Controller } from "@hotwired/stimulus"

// Fragments stay in the browser. Send the token only in a filtered form field.
export default class extends Controller {
  static targets = ["token"]

  connect() {
    this.tokenTarget.value = window.location.hash.slice(1)
    window.history.replaceState(window.history.state, "", window.location.pathname)
    this.element.requestSubmit()
  }
}
