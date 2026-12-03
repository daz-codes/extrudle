import { Controller } from "@hotwired/stimulus"

// Saves a small form as soon as a field is changed (on leaving it, or Enter),
// so it needs no Save button. The server answers JSON: { message } when saved,
// { error } with 422 when not. With data-autosave-refresh-value="true" the page
// is refreshed after saving (morphed, keeping the scroll), for pages where
// other parts depend on the value (e.g. what's still needed to finish a log).
//
//   <form data-controller="autosave" data-action="change->autosave#save submit->autosave#save">
//     … <span data-autosave-target="status" role="status"></span>
export default class extends Controller {
  static targets = ["status"]
  static values = { refresh: Boolean }

  save(event) {
    event?.preventDefault()
    if (!this.element.checkValidity()) {
      this.element.reportValidity()
      return
    }
    this.submit()
  }

  async submit() {
    const pending = (this.pending = Symbol())
    this.show("Saving…", "text-ink-600")
    let response, data = {}
    try {
      response = await fetch(this.element.action, {
        method: "POST",
        body: new FormData(this.element),
        headers: { Accept: "application/json" },
        credentials: "same-origin"
      })
      data = await response.json().catch(() => ({}))
    } catch {
      this.show("Not saved: no connection. Try again.", "text-bad-700")
      return
    }
    if (pending !== this.pending) return // a later change is being saved

    if (response.ok) {
      this.show(data.message || "Saved", "text-ok-700")
      if (this.refreshValue) window.Turbo.visit(window.location.href, { action: "replace" })
    } else {
      this.show(data.error || "Not saved", "text-bad-700")
    }
  }

  show(text, colour) {
    if (!this.hasStatusTarget) return
    this.statusTarget.textContent = text
    this.statusTarget.className = `text-sm font-semibold ${colour}`
  }
}
