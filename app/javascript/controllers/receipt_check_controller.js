import { Controller } from "@hotwired/stimulus"

// Goods in (Slice 16c): shows what's still due on the chosen PO line next to
// the bags entered so far, with the difference, so whoever unloads can answer
// "does it match?". A guide only: the answer is theirs (Q117).
export default class extends Controller {
  static targets = ["line", "summary"]

  connect() {
    this.update = this.update.bind(this)
    this.element.addEventListener("input", this.update)
    this.element.addEventListener("click", this.update) // adding and removing bags
    this.update()
  }

  disconnect() {
    this.element.removeEventListener("input", this.update)
    this.element.removeEventListener("click", this.update)
  }

  update() {
    // After the bag rows have changed.
    requestAnimationFrame(() => {
      const line = this.lineTargets.find((radio) => radio.checked)
      if (!line) return
      const dueG = parseInt(line.dataset.dueG, 10)
      const dueUnits = line.dataset.dueUnits === undefined ? null : parseInt(line.dataset.dueUnits, 10)
      const weights = [...this.element.querySelectorAll("input[name='receipt[bag_weights][]']")]
        .map((input) => this.grams(input.value)).filter((g) => g !== null)
      const units = weights.length
      const total = weights.reduce((sum, g) => sum + g, 0)

      const due = `Still due: ${dueUnits === null ? "" : `${this.count(dueUnits, "unit")}, `}${this.kg(dueG)}.`
      if (units === 0) {
        this.summaryTarget.textContent = due
        return
      }
      const parts = [`Entered: ${this.count(units, "unit")}, ${this.kg(total)}.`]
      const differences = []
      if (dueUnits !== null && units !== dueUnits) differences.push(this.count(Math.abs(units - dueUnits), units > dueUnits ? "unit more" : "unit fewer"))
      if (total !== dueG) differences.push(`${this.kg(Math.abs(total - dueG))} ${total > dueG ? "more" : "less"}`)
      parts.push(differences.length ? `Difference: ${differences.join(", ")}.` : "Same as the PO.")
      this.summaryTarget.textContent = `${due} ${parts.join(" ")}`
    })
  }

  count(n, word) {
    const [first, ...rest] = word.split(" ")
    return `${n} ${n === 1 ? first : `${first}s`}${rest.length ? ` ${rest.join(" ")}` : ""}`
  }

  // Whole grams from "1,000.5", or null when it isn't a weight.
  grams(text) {
    const match = text.replace(/,/g, "").trim().match(/^(\d+)(?:\.(\d{1,3}))?$/)
    if (!match) return null
    return parseInt(match[1], 10) * 1000 + parseInt((match[2] || "").padEnd(3, "0"), 10)
  }

  kg(grams) {
    const whole = Math.floor(grams / 1000).toLocaleString("en-GB")
    const rest = String(grams % 1000).padStart(3, "0").replace(/0+$/, "")
    return `${rest ? `${whole}.${rest}` : whole} kg`
  }
}
