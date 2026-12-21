// Times are milliseconds since the epoch. Each day carries its own slot count
// because the UK clock changes make some days shorter or longer.
export const SLOT_MS = 30 * 60 * 1000

export function slotTime(day, x, { left, right, width }) {
  if (x < left || x > right || width <= 0) return null
  const slot = Math.min(day.slots - 1, Math.floor(((x - left) / width) * day.slots))
  return day.start + slot * SLOT_MS
}

function dayAt(days, time) {
  return days.findIndex(({ start, slots }) => time >= start && time < start + slots * SLOT_MS)
}

function columnAt(day, time) {
  return Math.round((time - day.start) / SLOT_MS) + 1
}

export function pinnedBar(days, start, minutes) {
  const index = dayAt(days, start)
  if (index < 0) return null

  const column = columnAt(days[index], start)
  const remaining = days[index].slots - column + 1
  const span = Math.max(1, Math.min(Math.ceil(minutes * 60000 / SLOT_MS), remaining))
  return { index, column, span }
}

// Match Schedule::LineQueue's midpoint rule and check all crossed jobs.
export function insertion(queue, id, time) {
  const from = queue.findIndex((block) => block.id === id)
  if (from < 0 || queue.length < 2) return null

  const others = queue.filter((block) => block.id !== id)
  const index = others.findIndex((block) => Date.parse(block.startsAt) + block.minutes * 30000 > time)
  const to = index < 0 ? others.length : index
  const before = others[to - 1]
  const after = others[to]
  const join = after ? Date.parse(after.startsAt) : Date.parse(before.startsAt) + before.minutes * 60000
  const passed = others.slice(Math.min(from, to), Math.max(from, to))
  return { before, after, join, unchanged: from === to, stuck: passed.find((block) => block.stuck) }
}

// A join outside the visible week gets a label at the pointer instead.
export function insertionMarker(days, join, pointerAt) {
  const index = dayAt(days, join)
  if (index >= 0) return { index, column: columnAt(days[index], join), atEnd: false, offWeek: false }

  const end = days.findIndex((day) => join === day.start + day.slots * SLOT_MS)
  if (end >= 0) return { index: end, column: days[end].slots, atEnd: true, offWeek: false }

  const pointer = dayAt(days, pointerAt)
  return { index: pointer, column: columnAt(days[pointer], pointerAt), atEnd: false, offWeek: true }
}
