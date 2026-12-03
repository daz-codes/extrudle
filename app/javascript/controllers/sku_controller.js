import { Controller } from "@hotwired/stimulus"

// Spec form: fills the SKU in from the customer, width and thickness (asking
// the server, which knows the customer's short code and the SKUs already
// taken). Once someone types their own SKU it's left alone; clearing it, or
// "Make SKU from the details", turns filling back on.
export default class extends Controller {
  static targets = ["field", "customer", "width", "thickness"]
  static values = { url: String, id: Number, auto: Boolean }

  connect() {
    if (this.autoValue) this.refresh()
  }

  changed() {
    if (!this.autoValue) return
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.refresh(), 250)
  }

  typed() {
    this.autoValue = this.fieldTarget.value.trim() === ""
  }

  remake() {
    this.autoValue = true
    this.refresh()
  }

  async refresh() {
    if (!this.hasFieldTarget) return
    const params = new URLSearchParams({
      customer_id: this.customerTarget.value,
      width_mm: this.widthTarget.value,
      thickness_micron: this.thicknessTarget.value,
    })
    if (this.idValue) params.set("id", this.idValue)
    const response = await fetch(`${this.urlValue}?${params}`, { headers: { Accept: "text/plain" } })
    if (!response.ok || !this.autoValue) return
    const sku = (await response.text()).trim()
    if (sku) this.fieldTarget.value = sku
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
