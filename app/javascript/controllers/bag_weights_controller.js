import { Controller } from "@hotwired/stimulus"

// Goods in (Q26): one weight per bag. Adds and removes bag rows, keeps them
// numbered, and shows the running total. Enter in a bag's box moves to the
// next bag (adding one at the end), so a scale reading can be typed bag by bag.
export default class extends Controller {
  static targets = ["list", "template", "row", "label", "total"]
  static values = { max: Number }

  connect() {
    this.update()
  }

  add() {
    if (this.rowTargets.length >= this.maxValue) return
    this.listTarget.insertAdjacentHTML("beforeend", this.templateTarget.innerHTML)
    this.renumber()
    this.inputs.at(-1).focus()
    this.update()
  }

  remove(event) {
    const row = event.currentTarget.closest("[data-bag-weights-target=row]")
    if (this.rowTargets.length === 1) {
      this.inputs[0].value = ""
    } else {
      row.remove()
      this.renumber()
    }
    this.update()
  }

  next(event) {
    event.preventDefault()
    const index = this.inputs.indexOf(event.currentTarget)
    if (index === this.inputs.length - 1) {
      if (event.currentTarget.value.trim() !== "") this.add()
    } else {
      this.inputs[index + 1].focus()
    }
  }

  update() {
    const grams = this.inputs.map((input) => this.grams(input.value)).filter((g) => g !== null)
    const total = grams.reduce((sum, g) => sum + g, 0)
    const kg = (total / 1000).toLocaleString("en-GB", { maximumFractionDigits: 3 })
    this.totalTarget.textContent = grams.length === 0 ? "" : `${grams.length} ${grams.length === 1 ? "bag" : "bags"}, ${kg} kg in all`
  }

  renumber() {
    this.rowTargets.forEach((row, index) => {
      const number = index + 1
      const input = row.querySelector("input")
      input.id = `bag_weight_${number}`
      const label = row.querySelector("[data-bag-weights-target=label]")
      label.htmlFor = input.id
      label.textContent = `Bag ${number}`
    })
  }

  // Whole grams from "1,000.5", or null when it isn't a weight. Integer maths:
  // the browser total is only a guide, the server works out the real one.
  grams(text) {
    const match = text.replace(/,/g, "").trim().match(/^(\d+)(?:\.(\d{1,3}))?$/)
    if (!match) return null
    return parseInt(match[1], 10) * 1000 + parseInt((match[2] || "").padEnd(3, "0"), 10)
  }

  get inputs() {
    return this.rowTargets.map((row) => row.querySelector("input"))
  }
}
