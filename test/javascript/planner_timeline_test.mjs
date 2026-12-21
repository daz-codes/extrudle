import test from "node:test"
import assert from "node:assert/strict"
import { SLOT_MS, slotTime, pinnedBar, insertion, insertionMarker } from "../../app/javascript/planner_timeline.js"

const days = [{ start: 0, slots: 46 }, { start: 46 * SLOT_MS, slots: 48 }]
const queue = [1, 2, 3].map((id) => ({
  id, startsAt: new Date((id - 1) * SLOT_MS).toISOString(), minutes: 30
}))

test("the right edge stays in the last slot of a short day", () => {
  const rect = { left: 10, right: 470, width: 460 }
  assert.equal(slotTime(days[0], 470, rect), 45 * SLOT_MS)
  assert.equal(slotTime(days[0], 471, rect), null)
  assert.deepEqual(pinnedBar(days, 45 * SLOT_MS, 90), { index: 0, column: 46, span: 1 })
  assert.equal(pinnedBar(days, -SLOT_MS, 30), null)
})

test("a drop exactly at the midpoint goes after the job", () => {
  assert.equal(insertion(queue, 3, SLOT_MS / 2 - 1).after.id, 1)
  assert.equal(insertion(queue, 3, SLOT_MS / 2).after.id, 2)
  assert.equal(insertion(queue, 2, SLOT_MS).unchanged, true)
  assert.equal(insertion([queue[0]], 1, 0), null)
})

test("a started job blocks moves across it in either direction", () => {
  const blocks = [queue[0], { ...queue[1], stuck: "has started" }, queue[2]]
  assert.equal(insertion(blocks, 1, 3 * SLOT_MS).stuck.id, 2)
  assert.equal(insertion(blocks, 3, 0).stuck.id, 2)
  assert.equal(insertion(blocks, 1, 0).stuck, undefined)
})

test("markers distinguish midnight, the end of the week and off-screen joins", () => {
  assert.deepEqual(insertionMarker(days, 46 * SLOT_MS, 0), { index: 1, column: 1, atEnd: false, offWeek: false })
  assert.deepEqual(insertionMarker(days, 94 * SLOT_MS, 0), { index: 1, column: 48, atEnd: true, offWeek: false })
  assert.deepEqual(insertionMarker(days, -SLOT_MS, SLOT_MS), { index: 0, column: 2, atEnd: false, offWeek: true })
})
