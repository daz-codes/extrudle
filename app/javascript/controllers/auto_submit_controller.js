import { Controller } from "@hotwired/stimulus"

// Submits its form when a field changes, e.g. picking a day goes straight to it.
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
