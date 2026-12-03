import { Controller } from "@hotwired/stimulus"

// On the order form: the delivery site dropdown only offers the chosen
// customer's sites. Options carry data-customer-id.
export default class extends Controller {
  static targets = ["customer", "site"]

  connect() {
    this.filter()
  }

  filter() {
    if (!this.hasSiteTarget) return
    const customerId = this.hasCustomerTarget ? this.customerTarget.value : ""
    for (const option of this.siteTarget.options) {
      if (!option.value) continue
      const mine = option.dataset.customerId === customerId
      option.hidden = !mine
      option.disabled = !mine
      if (!mine && option.selected) this.siteTarget.value = ""
    }
  }
}
