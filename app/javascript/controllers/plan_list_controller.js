import { Controller } from "@hotwired/stimulus"

// Drag and drop in the planner's Plan view (Daz, 4 Dec 2026): each line's queue
// is a list of job cards side by side. A card is dragged by its grip within its
// line, or onto the other line's list. A line between rows shows where it will go;
// letting go sends PATCH …/place with the line and the row it goes before
// (none: the end), and the board comes back as a Turbo Stream. Nothing is
// planned in the browser.
//
// A card drags from anywhere on it except its buttons and links; a plain click
// still clicks. With a mouse or pen the drag starts after a few pixels. On a
// touch screen it needs a short press and hold first, so a swipe still scrolls
// the page.
// A drag starts after a few pixels, Esc cancels, and letting go anywhere that
// isn't a line's table changes nothing. Fixed (locked) rows aren't places in
// the queue, so nothing can be dropped next to one.
const MOVE_PX = 6
const HOLD_MS = 350
const EDGE_PX = 48
const SCROLL_PX = 14

export default class extends Controller {
  static targets = ["form", "line", "before", "body"]

  connect() {
    this.onMove = this.move.bind(this)
    this.onUp = this.up.bind(this)
    this.onTouchMove = (event) => this.dragging && event.preventDefault() // no scrolling mid-drag
    this.onContextMenu = (event) => this.pending && event.preventDefault() // a long press isn't a menu
  }

  disconnect() {
    this.cancel()
  }

  press(event) {
    if (!this.hasFormTarget || this.pending || this.submitting || event.button > 0) return

    const card = event.currentTarget
    if (event.target.closest("a, button, input, select, textarea, label, form")) return

    const touch = event.pointerType === "touch"
    this.pending = { row: card, url: card.dataset.placeUrl, pointerId: event.pointerId, x: event.clientX, y: event.clientY, touch }
    if (touch) {
      this.holdTimer = setTimeout(() => this.start(), HOLD_MS)
    } else {
      event.preventDefault() // no text selection while dragging
    }
    window.addEventListener("pointermove", this.onMove)
    window.addEventListener("pointerup", this.onUp)
    window.addEventListener("pointercancel", this.onUp)
    window.addEventListener("touchmove", this.onTouchMove, { passive: false })
    window.addEventListener("contextmenu", this.onContextMenu)
  }

  move(event) {
    const pending = this.pending
    if (!pending || event.pointerId !== pending.pointerId) return

    if (!this.dragging) {
      if (Math.hypot(event.clientX - pending.x, event.clientY - pending.y) < MOVE_PX) return
      if (pending.touch) return this.cancel() // moved before the hold: it's a scroll
      this.start()
    }
    event.preventDefault()
    this.placeGhost(event)
    this.findDrop(event)
    this.scrollNearEdge(event)
  }

  up(event) {
    if (!this.pending || event.pointerId !== this.pending.pointerId) return

    const drop = this.dragging && event.type === "pointerup" ? this.drop : null
    const url = this.pending.url
    this.cancel()
    if (drop) this.send(url, drop)
  }

  cancelOnEscape(event) {
    if (event.key === "Escape" && this.pending) this.cancel()
  }

  // Turbo replaces the board after a drop; until then, no new drags.
  send(url, drop) {
    this.submitting = true
    this.formTarget.action = url
    this.lineTarget.value = drop.lineId
    this.beforeTarget.value = drop.beforeId || ""
    this.formTarget.addEventListener("turbo:submit-end", () => { this.submitting = false }, { once: true })
    this.formTarget.requestSubmit()
  }

  start() {
    if (!this.pending || this.dragging) return
    this.dragging = true
    this.pending.row.classList.add("drag-source")
    document.documentElement.classList.add("planner-dragging")
    this.ghost = document.createElement("div")
    this.ghost.className = "plan-list-ghost"
    this.ghost.textContent = this.pending.row.dataset.label
    this.ghost.style.left = `${this.pending.x + 14}px`
    this.ghost.style.top = `${this.pending.y + 10}px`
    document.body.append(this.ghost)
  }

  placeGhost(event) {
    this.ghost.style.left = `${event.clientX + 14}px`
    this.ghost.style.top = `${event.clientY + 10}px`
  }

  // The table under the pointer, and the row the drop goes before.
  findDrop(event) {
    this.clearMarks()
    this.drop = null
    const under = document.elementFromPoint(event.clientX, event.clientY)
    const body = under && this.bodyTargets.find((target) => target.closest("section").contains(under))
    if (!body) return

    const rows = [...body.querySelectorAll("[data-block-id]")]
    const index = rows.findIndex((row) => {
      const box = row.getBoundingClientRect()
      return event.clientY < box.top + box.height / 2
    })
    const before = index === -1 ? null : rows[index]
    const after = index === -1 ? rows[rows.length - 1] : rows[index - 1]

    // Next to a fixed row isn't a place in the queue.
    if (before?.dataset.fixed || (!before && after?.dataset.fixed)) return

    this.drop = { lineId: body.dataset.lineId, beforeId: before?.dataset.blockId }
    if (before) before.classList.add("drop-before")
    else if (after) after.classList.add("drop-after")
    else body.querySelector("[data-empty]")?.classList.add("drop-before")
    this.ghost.textContent = `${this.pending.row.dataset.label} → line ${body.dataset.lineName}`
  }

  scrollNearEdge(event) {
    if (event.clientY < EDGE_PX) window.scrollBy(0, -SCROLL_PX)
    else if (event.clientY > window.innerHeight - EDGE_PX) window.scrollBy(0, SCROLL_PX)
  }

  clearMarks() {
    this.element.querySelectorAll(".drop-before, .drop-after").forEach((row) => row.classList.remove("drop-before", "drop-after"))
  }

  cancel() {
    clearTimeout(this.holdTimer)
    window.removeEventListener("touchmove", this.onTouchMove)
    window.removeEventListener("contextmenu", this.onContextMenu)
    window.removeEventListener("pointermove", this.onMove)
    window.removeEventListener("pointerup", this.onUp)
    window.removeEventListener("pointercancel", this.onUp)
    this.pending?.row?.classList.remove("drag-source")
    document.documentElement.classList.remove("planner-dragging")
    this.ghost?.remove()
    this.ghost = null
    this.clearMarks()
    this.pending = null
    this.dragging = false
    this.drop = null
  }
}
