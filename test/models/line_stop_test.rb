require "test_helper"

class LineStopTest < ActiveSupport::TestCase
  include ScheduleTestHelper

  setup do
    travel_to at("2026-11-21 01:00") # Saturday night
    @editor = Schedule::Editor.new(lines(:d1))
    # Friday 06:00: a job running, another after it, then a fixed engineer visit on Monday.
    @running = @editor.add_job(sales_order_lines(:bf_open_700), planned_g: 3_800_000, starts_at: at("2026-11-20 06:00"))
    @next = @editor.add_job(sales_order_lines(:bf_overdue_700), planned_g: 1_900_000)
    @visit = @editor.add(block("planned_maintenance", 120, locked: true, starts_at: at("2026-11-23 10:00")))
    start = ProductionRun::Start.new(schedule_block: @running, started_at: at("2026-11-20 06:00"))
    assert start.save, start.errors.full_messages.to_sentence
  end

  test "restarting puts the stop on the plan after the running job, and the rest move later" do
    next_was = @next.reload.starts_at
    stop = LineStop.create!(line: lines(:d1), stopped_at: at("2026-11-21 00:40"), reason: "Screen changer blocked")

    travel_to at("2026-11-21 07:55")
    stop.restart!(at: Time.current)

    assert_equal [ 435, 450 ], [ stop.minutes, stop.planned_minutes ]
    block = stop.schedule_block
    assert block.unplanned_maintenance?
    assert_equal "Extruder stopped Sat 21 Nov 00:40 – 07:55: Screen changer blocked", block.notes
    order = lines(:d1).schedule_blocks.reload.ordered.reject(&:changeover?)
    assert_equal [ @running, block, @next, @visit ].map(&:id), order.map(&:id)
    assert_equal [ @running.reload.ends_at, next_was + 450.minutes ], [ block.starts_at, @next.reload.starts_at ]
    assert_equal at("2026-11-23 10:00"), @visit.reload.starts_at, "a fixed block keeps its time"
  end

  test "a stop also goes into a plan being drafted, so publishing keeps it" do
    PlanDraft.start!
    stop = LineStop.create!(line: lines(:d1), stopped_at: at("2026-11-21 00:40"))
    stop.restart!(at: at("2026-11-21 01:00"))

    draft = PlanDraft.current
    copy = draft.blocks.find_by!(kind: "unplanned_maintenance", line: lines(:d1))
    queue = draft.blocks.where(line: lines(:d1)).order(:starts_at).reject(&:changeover?)
    assert_equal [ @running.id, copy.id ], [ queue.first.source_block_id, queue.second.id ]

    assert_equal stop.schedule_block, copy.source_block, "the copy is of the live stop block"

    live = stop.schedule_block
    Schedule::Publish.new(draft).call
    assert_equal [ live.id ], ScheduleBlock.live.where(line: lines(:d1), kind: "unplanned_maintenance").ids, "the same block, not a new one"
    assert_equal live, stop.reload.schedule_block
  end

  test "a log that had already finished doesn't place the stop: it goes in by time" do
    @running.production_run.update_columns(status: "finished", ended_at: at("2026-11-21 02:00"))
    travel_to at("2026-11-21 04:00")
    assert_operator @next.reload.starts_at, :<=, at("2026-11-21 03:00"), "the next job is on the plan by 03:00"
    stop = LineStop.create!(line: lines(:d1), stopped_at: at("2026-11-21 03:00"))
    stop.restart!(at: at("2026-11-21 03:30"))

    order = lines(:d1).schedule_blocks.reload.ordered.reject(&:changeover?)
    assert_equal [ @running, @next, stop.schedule_block, @visit ].map(&:id), order.map(&:id), "after the job planned at 03:00, not the finished one"
  end

  test "one open stop per line, never in the future, and it restarts after it stopped" do
    stop = LineStop.create!(line: lines(:d1), stopped_at: at("2026-11-21 00:40"))
    assert_not LineStop.new(line: lines(:d1), stopped_at: at("2026-11-21 00:50")).valid?
    assert LineStop.new(line: lines(:d2), stopped_at: at("2026-11-21 00:50")).valid?
    assert_not LineStop.new(line: lines(:d2), stopped_at: at("2026-11-21 03:00")).valid?

    assert_raises(ActiveRecord::RecordInvalid) { stop.restart!(at: at("2026-11-21 00:30")) }
    assert stop.reload.open?
    assert_not ScheduleBlock.exists?(kind: "unplanned_maintenance"), "nothing went on the plan"
  end

  test "a short stop still takes a whole slot" do
    stop = LineStop.create!(line: lines(:d1), stopped_at: at("2026-11-21 00:40"))
    stop.restart!(at: at("2026-11-21 00:45"))
    assert_equal 30, stop.schedule_block.duration_minutes
  end
end
