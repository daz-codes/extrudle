import { Controller } from "@hotwired/stimulus"

// PO lines bought by the pallet (Slice 16a): fills in the total weight from
// pallets × weight per pallet as they're typed, and locks it while both are
// filled. Integer grams only; the server works out the real total the same way.
export default class extends Controller {
  static targets = ["pallets", "perPallet", "total"]

  connect() {
    this.update()
  }

  update() {
    const pallets = this.palletsTarget.value.trim().match(/^\d+$/) ? parseInt(this.palletsTarget.value, 10) : null
    const perPallet = this.grams(this.perPalletTarget.value)
    const byPallet = pallets !== null && pallets > 0 && perPallet !== null && perPallet > 0
    this.totalTarget.readOnly = byPallet
    if (byPallet) this.totalTarget.value = this.kg(pallets * perPallet)
  }

  // Whole grams from "1,000.5", or null when it isn't a weight.
  grams(text) {
    const match = text.replace(/,/g, "").trim().match(/^(\d+)(?:\.(\d{1,3}))?$/)
    if (!match) return null
    return parseInt(match[1], 10) * 1000 + parseInt((match[2] || "").padEnd(3, "0"), 10)
  }

  // "4,400" or "4,400.5" from grams.
  kg(grams) {
    const whole = Math.floor(grams / 1000).toLocaleString("en-GB")
    const rest = String(grams % 1000).padStart(3, "0").replace(/0+$/, "")
    return rest ? `${whole}.${rest}` : whole
  }
}
