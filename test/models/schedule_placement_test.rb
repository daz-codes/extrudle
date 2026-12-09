require "test_helper"

# Where the planner puts and moves jobs (Daz, 4 Dec 2026): never in the past,
# not long before they're required, in required-date order, and between lines.
class SchedulePlacementTest < ActiveSupport::TestCase
  include ScheduleTestHelper

  setup do
    travel_to at("2026-11-18 10:10") # Wednesday
    @d1, @d2 = lines(:d1), lines(:d2)
  end

  teardown { Company.details[:plan_days_before_required] = nil }

  test "a job that hasn't started is never planned in the past" do
    job = Schedule::Editor.new(@d1).add_job(stock_order_line(kg: 500), duration_minutes: 60, starts_at: at(MONDAY_6AM))
    assert_equal at("2026-11-18 10:30"), job.starts_at, "the next slot after now, not Monday"
  end

  test "a job that has started keeps its place in the past" do
    job = Schedule::Editor.new(@d1).add_job(sales_order_lines(:bf_open_700), planned_g: 1_900_000)
    assert ProductionRun::Start.new(schedule_block: job, started_at: at("2026-11-18 10:00")).save
    travel_to at("2026-11-19 09:00")
    Schedule::Editor.new(@d1).reflow
    assert_equal at("2026-11-18 10:30"), job.reload.starts_at
  end

  test "with the limit on, a job isn't planned more than a week before it's required" do
    Company.details[:plan_days_before_required] = 7
    january = stock_order_line(kg: 500, required_on: Date.new(2027, 1, 5))
    job = Schedule::Editor.new(@d1).add_job(january, duration_minutes: 60)
    assert_equal ProductionDay.start_of(Date.new(2026, 12, 29)), job.starts_at
    assert_equal ProductionDay.start_of(Date.new(2026, 12, 29)), Schedule.not_before(job)
  end

  test "a new job goes into the queue in required-date order" do
    editor = Schedule::Editor.new(@d1)
    later = editor.add_job(stock_order_line(kg: 500, required_on: Date.new(2026, 12, 20)), duration_minutes: 60)
    sooner = editor.add_job(stock_order_line(kg: 500, required_on: Date.new(2026, 12, 1)), duration_minutes: 60)
    assert_equal [ sooner, later ].map(&:id), @d1.schedule_blocks.reload.ordered.select(&:job?).map(&:id)
  end

  test "place moves a block before another on its line, or to the end" do
    editor = Schedule::Editor.new(@d1)
    a = editor.add(block("no_orders", 60, notes: "A"))
    b = editor.add(block("no_orders", 60, notes: "B"))
    c = editor.add(block("no_orders", 60, notes: "C"))
    editor.place(c, before: a)
    assert_equal [ c, a, b ].map(&:id), @d1.schedule_blocks.reload.ordered.map(&:id)
    editor.place(c)
    assert_equal [ a, b, c ].map(&:id), @d1.schedule_blocks.reload.ordered.map(&:id)
    editor.place(b, before: b)
    assert_equal [ a, b, c ].map(&:id), @d1.schedule_blocks.reload.ordered.map(&:id), "dropped where it was"
  end

  test "take moves a job to the other line, and both lines reflow" do
    d1 = Schedule::Editor.new(@d1)
    first = d1.add_job(stock_order_line(kg: 500), duration_minutes: 120)
    second = d1.add_job(stock_order_line(kg: 500), duration_minutes: 120)
    there = Schedule::Editor.new(@d2).add(block("planned_maintenance", 60))

    Schedule::Editor.new(@d2).take(first, before: there)
    assert_equal [ first.id, there.id ], @d2.schedule_blocks.reload.ordered.map(&:id)
    assert_equal [ second.id ], @d1.schedule_blocks.reload.ordered.map(&:id)
    assert_equal at("2026-11-18 10:30"), second.reload.starts_at, "D1 closes the gap"
    assert_equal first.reload.ends_at, there.reload.starts_at
  end

  test "a job that has started or a fixed block stays on its line" do
    job = Schedule::Editor.new(@d1).add_job(sales_order_lines(:bf_open_700), planned_g: 1_900_000)
    assert ProductionRun::Start.new(schedule_block: job).save
    assert_raises(Schedule::Error) { Schedule::Editor.new(@d2).take(job) }

    fixed = Schedule::Editor.new(@d1).add(block("planned_maintenance", 60, locked: true, starts_at: at("2026-11-20 10:00")))
    assert_raises(Schedule::Error) { Schedule::Editor.new(@d2).take(fixed) }
    assert_equal @d1, fixed.reload.line
  end

  test "moves between lines in a draft stay in the draft until published" do
    live = Schedule::Editor.new(@d1).add_job(stock_order_line(kg: 500), duration_minutes: 60)
    draft = PlanDraft.start!
    copy = draft.blocks.find_by!(source_block: live)
    Schedule::Editor.new(@d2, plan: Schedule::Plan.new(draft)).take(copy)
    assert_equal [ @d2, @d1 ], [ copy.reload.line, live.reload.line ]

    Schedule::Publish.new(draft).call
    assert_equal @d2, live.reload.line
  end

  test "the catch-up job moves jobs whose time has passed up to now" do
    job = Schedule::Editor.new(@d1).add_job(stock_order_line(kg: 500), duration_minutes: 60)
    travel_to at("2026-11-20 13:40")
    PlanCatchUpJob.perform_now
    assert_equal at("2026-11-20 14:00"), job.reload.starts_at
  end
end
