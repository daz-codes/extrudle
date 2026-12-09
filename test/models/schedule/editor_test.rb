require "test_helper"

class Schedule::EditorTest < ActiveSupport::TestCase
  include ScheduleTestHelper

  setup do
    travel_to at(MONDAY_6AM)
    @d1 = lines(:d1)
    @editor = Schedule::Editor.new(@d1)
    @order_line = sales_order_lines(:bf_open_700) # 10 t of BF-700-250, the only line on SO-00001
  end

  test "add_job plans what's left of the order line and times it from the rate" do
    job = @editor.add_job(@order_line)
    assert_equal 10_000_000, job.planned_g
    assert_equal 3_180, job.duration_minutes
    assert_equal [ at(MONDAY_6AM), at("2026-11-18 11:00") ], [ job.starts_at, job.ends_at ]
  end

  test "the order becomes scheduled when every line is fully planned, and open again when not" do
    order = @order_line.sales_order
    job = @editor.add_job(@order_line, planned_g: 6_000_000)
    assert order.reload.open?, "only 6 of 10 t planned"

    Schedule::Editor.new(lines(:d2)).add_job(@order_line) # the other 4 t on D2
    assert order.reload.scheduled?
    assert_equal 4_000_000, lines(:d2).schedule_blocks.first.planned_g

    @editor.remove(job)
    assert order.reload.open?
  end

  test "can't plan a fully planned line or a finished order" do
    @editor.add_job(@order_line)
    error = assert_raises(Schedule::Error) { @editor.add_job(@order_line) }
    assert_match(/already fully planned/, error.message)

    error = assert_raises(Schedule::Error) { @editor.add_job(sales_order_lines(:bf_dispatched_700)) }
    assert_match(/dispatched/, error.message)
  end

  test "adds a changeover between jobs for different specs, using the line default" do
    @editor.add_job(@order_line, planned_g: 190_000)
    append_job(@editor, stock_order_line)

    assert_equal %w[job changeover job], @d1.schedule_blocks.ordered.map(&:kind)
    changeover = @d1.schedule_blocks.changeover.first
    assert_equal 60, changeover.duration_minutes
    assert_equal [ at("2026-11-16 07:00"), at("2026-11-16 08:00") ], [ changeover.starts_at, changeover.ends_at ]
  end

  test "no changeover between jobs for the same spec" do
    @editor.add_job(@order_line, planned_g: 190_000)
    @editor.add_job(sales_order_lines(:bf_overdue_700))
    assert_equal %w[job job], @d1.schedule_blocks.ordered.map(&:kind)
  end

  test "inserting a different spec between two jobs adds changeovers on both sides" do
    @editor.add_job(@order_line, planned_g: 190_000)
    @editor.add_job(sales_order_lines(:bf_overdue_700))
    @editor.add_job(stock_order_line, position: 2)

    assert_equal %w[job changeover job changeover job], @d1.schedule_blocks.ordered.map(&:kind)
  end

  test "changeover rounds the line default up to a slot, and is skipped when the default is 0" do
    @d1.update!(default_changeover_minutes: 45)
    @editor.add_job(@order_line, planned_g: 190_000)
    @editor.add_job(stock_order_line)
    assert_equal 60, @d1.schedule_blocks.changeover.first.duration_minutes

    lines(:d2).update!(default_changeover_minutes: 0)
    d2 = Schedule::Editor.new(lines(:d2))
    d2.add_job(sales_order_lines(:bf_overdue_700))
    d2.add_job(stock_order_line)
    assert_equal %w[job job], lines(:d2).schedule_blocks.ordered.map(&:kind)
  end

  test "add at a position inserts before the block there and later blocks shift" do
    first = @editor.add(block("no_orders", 60))
    second = @editor.add(block("no_orders", 30))
    inserted = @editor.add(block("changeover", 90), position: 1)

    assert_equal [ inserted, first, second ].map(&:id), @d1.schedule_blocks.ordered.map(&:id)
    assert_equal [ [ "changeover", "Mon 06:00", "Mon 07:30" ], [ "no_orders", "Mon 07:30", "Mon 08:30" ], [ "no_orders", "Mon 08:30", "Mon 09:00" ] ], timeline(@d1)
  end

  test "move up and down swap with the neighbour and re-time" do
    a = @editor.add(block("no_orders", 60))
    b = @editor.add(block("changeover", 30))
    c = @editor.add(block("no_orders", 90))

    @editor.move(c, :up)
    assert_equal [ a, c, b ].map(&:id), @d1.schedule_blocks.ordered.map(&:id)
    @editor.move(a, :down)
    assert_equal [ c, a, b ].map(&:id), @d1.schedule_blocks.ordered.map(&:id)
    assert_equal [ [ "no_orders", "Mon 06:00", "Mon 07:30" ], [ "no_orders", "Mon 07:30", "Mon 08:30" ], [ "changeover", "Mon 08:30", "Mon 09:00" ] ], timeline(@d1)

    @editor.move(c, :up) # already first: no change
    @editor.move(b, :down) # already last: no change
    assert_equal [ c, a, b ].map(&:id), @d1.schedule_blocks.ordered.map(&:id)
  end

  test "move_to puts a block at a position" do
    a = @editor.add(block("no_orders", 30))
    b = @editor.add(block("no_orders", 30))
    c = @editor.add(block("no_orders", 30))
    @editor.move_to(c, 1)
    assert_equal [ c, a, b ].map(&:id), @d1.schedule_blocks.ordered.map(&:id)
  end

  test "move_to_time puts a block before the first block whose midpoint is after the time" do
    a = @editor.add(block("no_orders", 60)) # Mon 06:00–07:00, midpoint 06:30
    b = @editor.add(block("no_orders", 60)) # 07:00–08:00, midpoint 07:30
    c = @editor.add(block("no_orders", 60)) # 08:00–09:00, midpoint 08:30
    order = -> { @d1.schedule_blocks.ordered.map(&:id) }

    @editor.move_to_time(c, at("2026-11-16 07:00")) # left half of b
    assert_equal [ a, c, b ].map(&:id), order.call
    assert_equal [ [ "no_orders", "Mon 06:00", "Mon 07:00" ], [ "no_orders", "Mon 07:00", "Mon 08:00" ], [ "no_orders", "Mon 08:00", "Mon 09:00" ] ], timeline(@d1)

    @editor.move_to_time(a, at("2026-11-16 08:30")) # right half of b, now 08:00–09:00
    assert_equal [ c, b, a ].map(&:id), order.call

    @editor.move_to_time(c, at("2026-11-18 12:00")) # long after the end
    assert_equal [ b, a, c ].map(&:id), order.call

    @editor.move_to_time(c, at("2026-11-15 12:00")) # before the queue starts
    assert_equal [ c, b, a ].map(&:id), order.call
    assert_equal at(MONDAY_6AM), @d1.queue_starts_at, "the queue start doesn't change"
  end

  test "move_to_time dropped on its own place, or with no time, changes nothing" do
    a = @editor.add(block("no_orders", 60))
    b = @editor.add(block("no_orders", 60))
    @editor.move_to_time(b, at("2026-11-16 07:30"))
    assert_equal [ a, b ].map(&:id), @d1.schedule_blocks.ordered.map(&:id)

    assert_raises(Schedule::Error) { @editor.move_to_time(b, nil) }
  end

  test "move_to_time rebuilds changeovers and skips over locked blocks" do
    first = @editor.add_job(@order_line, planned_g: 190_000) # BF-700, 1 h
    stock = @editor.add_job(stock_order_line)                 # stock spec: changeover before it
    assert_equal %w[job changeover job], @d1.schedule_blocks.ordered.map(&:kind)

    @editor.move_to_time(stock, at(MONDAY_6AM))
    assert_equal [ stock.id, nil, first.id ], @d1.schedule_blocks.ordered.map { _1.job? ? _1.id : nil }
    assert_equal %w[job changeover job], @d1.schedule_blocks.ordered.map(&:kind)

    maintenance = @editor.add(block("planned_maintenance", 60, locked: true, starts_at: at("2026-11-16 12:00")))
    assert_raises(Schedule::Error) { @editor.move_to_time(maintenance, at(MONDAY_6AM)) }
    assert_raises(Schedule::Error) { @editor.move_to_time(@d1.schedule_blocks.changeover.first, at(MONDAY_6AM)) }
  end

  test "move_to_time won't move a started job or move a job past one" do
    started = planned_job(starts_at: at(MONDAY_6AM))
    assert ProductionRun::Start.new(schedule_block: started).tap { _1.user = users(:floor) }.save
    later = @editor.add(block("no_orders", 60))

    error = assert_raises(Schedule::Error) { @editor.move_to_time(later, at(MONDAY_6AM)) }
    assert_match "has started", error.message
    assert_raises(Schedule::Error) { @editor.move_to_time(started, at("2026-11-20 06:00")) }
    assert_equal [ started.id, later.id ], @d1.schedule_blocks.ordered.map(&:id)
  end

  test "a block can't be fixed at a time over a started job, as that would push the running job back" do
    started = planned_job(starts_at: at(MONDAY_6AM))
    assert ProductionRun::Start.new(schedule_block: started).tap { _1.user = users(:floor) }.save
    maintenance = @editor.add(block("planned_maintenance", 60))

    error = assert_raises(Schedule::Error) { @editor.lock(maintenance, starts_at: started.starts_at + 1.hour) }
    assert_match "#{started} has started and runs until", error.message
    assert_equal at(MONDAY_6AM), started.reload.starts_at
    assert_not maintenance.reload.locked?

    @editor.lock(maintenance, starts_at: started.ends_at)
    assert_equal [ started.ends_at, true ], [ maintenance.reload.starts_at, maintenance.locked? ]
  end

  test "the line keeps its start when the first block is removed or moved down" do
    a = @editor.add(block("no_orders", 60))
    @editor.add(block("changeover", 30))
    travel_to at("2026-11-16 09:00")

    @editor.remove(a)
    assert_equal [ [ "changeover", "Mon 06:00", "Mon 06:30" ] ], timeline(@d1)
  end

  test "resize non-job blocks; jobs with a rate are sized by weight" do
    gap = @editor.add(block("no_orders", 60))
    @editor.resize(gap, 120)
    assert_equal 120, gap.reload.duration_minutes

    job = @editor.add_job(@order_line)
    assert_raises(Schedule::Error) { @editor.resize(job, 60) }

    @editor.replan(job, 1_900_000)
    assert_equal 600, job.reload.duration_minutes
  end

  test "jobs with no rate keep a manual duration that can be resized" do
    job = @editor.add_job(stock_order_line, duration_minutes: 240)
    assert_equal 240, job.duration_minutes
    @editor.resize(job, 300)
    assert_equal 300, job.reload.duration_minutes
  end

  test "invalid durations are reported as schedule errors" do
    gap = @editor.add(block("no_orders", 60))
    error = assert_raises(Schedule::Error) { @editor.resize(gap, 45) }
    assert_match(/multiple of 30/, error.message)
  end

  test "lock pins a block at a time; unlock returns it to the queue" do
    a = @editor.add(block("no_orders", 60))
    visit = @editor.add(block("planned_maintenance", 120))
    @editor.lock(visit, starts_at: at("2026-11-17 13:50"))
    assert_equal [ at("2026-11-17 14:00"), at("2026-11-17 16:00") ], [ visit.reload.starts_at, visit.ends_at ]

    @editor.move(a, :down)
    assert_equal at("2026-11-17 14:00"), visit.reload.starts_at, "locked blocks don't move"

    @editor.unlock(visit)
    assert_equal [ [ "no_orders", "Mon 06:00", "Mon 07:00" ], [ "planned_maintenance", "Mon 07:00", "Mon 09:00" ] ], timeline(@d1)
  end

  test "locked blocks can't be moved, need a start, and can't overlap" do
    visit = @editor.add(block("planned_maintenance", 120, locked: true, starts_at: at("2026-11-16 14:00")))
    assert_raises(Schedule::Error) { @editor.move(visit, :up) }
    assert_raises(Schedule::Error) { @editor.add(block("planned_maintenance", 60, locked: true)) }

    error = assert_raises(Schedule::Error) { @editor.add(block("unplanned_maintenance", 60, locked: true, starts_at: at("2026-11-16 15:00"))) }
    assert_match(/overlaps the locked/, error.message)
  end

  test "the first block on an empty line can set when the queue starts" do
    @editor.add(block("planned_maintenance", 60, locked: true, starts_at: at("2026-11-16 20:00")))
    job = @editor.add_job(sales_order_lines(:bf_open_700), planned_g: 190_000, starts_at: at("2026-11-16 07:45"))
    assert_equal at("2026-11-16 08:00"), job.starts_at

    later = @editor.add(block("no_orders", 60))
    assert_equal at("2026-11-16 09:00"), later.starts_at, "later blocks keep the queue's start"
  end

  test "start_at moves the whole queue" do
    @editor.add(block("no_orders", 60))
    @editor.start_at(at("2026-11-23 06:00"))
    assert_equal [ [ "no_orders", "Mon 06:00", "Mon 07:00" ] ], timeline(@d1)
    assert_equal at("2026-11-23 06:00"), @d1.schedule_blocks.first.starts_at
  end

  test "cancelling an order takes its jobs off every line and closes the gap" do
    order = @order_line.sales_order
    @editor.add_job(@order_line, planned_g: 190_000)
    after = @editor.add(block("no_orders", 60))
    Schedule::Editor.new(lines(:d2)).add_job(@order_line)

    order.cancel!
    assert order.reload.cancelled?
    assert_empty ScheduleBlock.jobs.where(sales_order_line: @order_line)
    assert_equal at(MONDAY_6AM), after.reload.starts_at
  end

  test "an order line on the planner can't be deleted" do
    @editor.add_job(@order_line)
    assert_not @order_line.destroy
  end

  test "changing an order line's quantity updates the order's scheduled status" do
    order = @order_line.sales_order
    @editor.add_job(@order_line)
    assert order.reload.scheduled?

    @order_line.update!(quantity: "12000")
    assert order.reload.open?, "2 t more now needs planning"
  end

  # --- Review fixes ---

  test "the queue's start is stored, so a locked block that pushed it later doesn't shift it for good" do
    visit = @editor.add(block("planned_maintenance", 240, locked: true, starts_at: at(MONDAY_6AM)))
    job = @editor.add_job(@order_line, planned_g: 190_000, starts_at: at(MONDAY_6AM))
    assert_equal at("2026-11-16 10:00"), job.reload.starts_at
    assert_equal at(MONDAY_6AM), @d1.reload.queue_starts_at

    @editor.remove(visit)
    assert_equal at(MONDAY_6AM), job.reload.starts_at, "the line no longer sits idle from 06:00"
  end

  test "a rate change keeps the stored queue start" do
    visit = @editor.add(block("planned_maintenance", 240, locked: true, starts_at: at(MONDAY_6AM)))
    job = @editor.add_job(@order_line, planned_g: 190_000, starts_at: at(MONDAY_6AM))
    Schedule::Editor.new(@d1).remove(visit)
    line_rates(:bf_700_d1).update!(kg_per_hour: 95)
    assert_equal [ at(MONDAY_6AM), at("2026-11-16 08:00") ], [ job.reload.starts_at, job.ends_at ]
  end

  test "removing a job between two of the same spec removes both changeovers" do
    @editor.add_job(@order_line, planned_g: 190_000)
    middle = append_job(@editor, stock_order_line)
    append_job(@editor, sales_order_lines(:bf_overdue_700))
    assert_equal %w[job changeover job changeover job], @d1.schedule_blocks.ordered.map(&:kind)

    @editor.remove(middle)
    assert_equal %w[job job], @d1.schedule_blocks.ordered.map(&:kind)
  end

  test "moving a job swaps it with the previous job, and the changeover follows" do
    a = @editor.add_job(@order_line, planned_g: 190_000)
    b = @editor.add_job(stock_order_line)
    @editor.move(b, :up)

    assert_equal [ [ "job", b.id ], [ "changeover", nil ], [ "job", a.id ] ],
                 @d1.schedule_blocks.ordered.map { [ _1.kind, (_1.id if _1.job?) ] }
    assert_equal 1, @d1.schedule_blocks.changeover.count
  end

  test "cancelling an order leaves no stray changeovers" do
    @editor.add_job(@order_line, planned_g: 190_000)
    stock = stock_order_line
    @editor.add_job(stock)
    stock.sales_order.cancel!
    assert_equal %w[job], @d1.schedule_blocks.ordered.map(&:kind)
  end

  test "a changeover the planner added counts, so no automatic one is doubled up" do
    @editor.add_job(@order_line, planned_g: 190_000)
    manual = @editor.add(block("changeover", 120))
    append_job(@editor, stock_order_line)

    changeovers = @d1.schedule_blocks.changeover.to_a
    assert_equal [ manual.id ], changeovers.map(&:id)
    assert_not changeovers.first.automatic?
  end

  test "automatic changeovers can't be moved or removed by hand" do
    @editor.add_job(@order_line, planned_g: 190_000)
    @editor.add_job(stock_order_line)
    changeover = @d1.schedule_blocks.changeover.first
    assert changeover.automatic?
    assert_raises(Schedule::Error) { @editor.remove(changeover) }
    assert_raises(Schedule::Error) { @editor.move(changeover, :up) }
  end

  test "positions below 1 are a planner error, not a crash" do
    a = @editor.add(block("no_orders", 30))
    assert_raises(Schedule::Error) { @editor.move_to(a, 0) }
    assert_raises(Schedule::Error) { @editor.add_job(@order_line, position: 0) }
    assert_raises(Schedule::Error) { @editor.add(block("no_orders", 30), position: -1) }
  end

  test "unlocking a block before the queue keeps its time and the queue starts there" do
    trial = @editor.add(block("no_orders", 120, locked: true, starts_at: at(MONDAY_6AM)))
    job = @editor.add_job(@order_line, planned_g: 190_000, starts_at: at("2026-11-16 14:00"))

    @editor.unlock(trial)
    assert_equal at(MONDAY_6AM), trial.reload.starts_at
    assert_equal at("2026-11-16 08:00"), job.reload.starts_at
    assert_equal at(MONDAY_6AM), @d1.reload.queue_starts_at
  end

  test "jobs for a dispatched order can't be replanned, moved, resized or removed" do
    job = @editor.add_job(@order_line, planned_g: 190_000)
    other = @editor.add(block("no_orders", 60))
    @order_line.sales_order.update_column(:status, "dispatched")

    assert_raises(Schedule::Error) { @editor.replan(job, 380_000) }
    assert_raises(Schedule::Error) { @editor.remove(job) }
    assert_raises(Schedule::Error) { @editor.move(job, :down) }
    assert_raises(Schedule::Error) { @editor.move(other, :up) }
  end

  test "an order line's spec can't change while it's planned" do
    @editor.add_job(@order_line, planned_g: 190_000)
    assert_not @order_line.update(product_spec: product_specs(:stock))
    assert_match(/Take it off the plan first/, @order_line.errors.full_messages.to_sentence)
  end

  test "deleting the only unplanned line makes the order scheduled" do
    order = @order_line.sales_order
    unplanned = order.lines.create!(product_spec: product_specs(:stock), quantity: "500")
    @editor.add_job(@order_line)
    assert order.reload.open?

    unplanned.destroy!
    assert order.reload.scheduled?
  end

  test "a rate change that would make locked blocks overlap isn't saved" do
    job = @editor.add_job(@order_line, planned_g: 760_000) # 4 h at 190 kg/h
    @editor.lock(job, starts_at: at("2026-11-17 06:00"))
    @editor.add(block("planned_maintenance", 60, locked: true, starts_at: at("2026-11-17 10:00")))

    rate = line_rates(:bf_700_d1)
    assert_not rate.update(kg_per_hour: 95)
    assert_match(/clash with the plan on line D1/, rate.errors.full_messages.to_sentence)
    assert_equal 190, rate.reload.kg_per_hour
    assert_equal at("2026-11-17 10:00"), job.reload.ends_at
  end

  test "update applies several changes in one reflow" do
    job = @editor.add_job(@order_line, planned_g: 190_000)
    reflows = 0
    counter = Module.new { define_method(:call) { reflows += 1; super() } }
    Schedule::Reflow.prepend(counter)

    @editor.update(job, planned_g: 380_000, locked: true, starts_at: at("2026-11-17 08:10"), notes: "Trial")
    assert_equal 1, reflows
    job.reload
    assert_equal [ 380_000, true, at("2026-11-17 08:30"), "Trial" ], [ job.planned_g, job.locked?, job.starts_at, job.notes ]
  ensure
    counter&.send(:remove_method, :call)
  end

  test "lock, unlock and notes are refused for dispatched orders" do
    job = @editor.add_job(@order_line, planned_g: 190_000)
    @order_line.sales_order.update_column(:status, "dispatched")
    assert_raises(Schedule::Error) { @editor.lock(job, starts_at: at("2026-11-17 08:00")) }
    assert_raises(Schedule::Error) { @editor.update(job, notes: "x") }
  end

  test "a failed edit leaves the line's queue start as stored" do
    @editor.add(block("no_orders", 60), starts_at: at(MONDAY_6AM))
    assert_raises(Schedule::Error) { @editor.add(block("no_orders", 45), starts_at: at("2026-11-23 06:00")) }
    assert_equal at(MONDAY_6AM), @d1.queue_starts_at
  end

  test "rearrange sets the whole queue, adds new blocks, takes off the rest and rebuilds changeovers" do
    job = @editor.add_job(@order_line, starts_at: at(MONDAY_6AM))
    idle = @editor.add(block("no_orders", 60))
    gone = @editor.add(block("no_orders", 120))
    visit = @editor.add(block("planned_maintenance", 60, locked: true, starts_at: at("2026-11-25 06:00")))
    stock = ScheduleBlock.new(kind: "job", sales_order_line: stock_order_line, planned_g: 1_000_000, duration_minutes: 120)

    @editor.rearrange([ idle, stock, job ])
    assert_equal [ [ "no_orders", "Mon 06:00", "Mon 07:00" ], [ "job", "Mon 07:00", "Mon 09:00" ], [ "changeover", "Mon 09:00", "Mon 10:00" ] ],
                 timeline(@d1).first(3)
    assert_not ScheduleBlock.exists?(gone.id)
    assert_equal [ at("2026-11-25 06:00"), true ], [ visit.reload.starts_at, visit.locked? ]
    assert_equal @d1, stock.reload.line
  end

  test "rearrange won't take off a started job, put a locked block in the queue or take another line's block" do
    started = planned_job(starts_at: at(MONDAY_6AM))
    assert ProductionRun::Start.new(schedule_block: started).tap { _1.user = users(:floor) }.save
    visit = @editor.add(block("planned_maintenance", 60, locked: true, starts_at: at("2026-11-25 06:00")))
    other = Schedule::Editor.new(lines(:d2)).add(block("no_orders", 60), starts_at: at(MONDAY_6AM))

    assert_match "has started", assert_raises(Schedule::Error) { @editor.rearrange([]) }.message
    assert_raises(Schedule::Error) { @editor.rearrange([ started, visit ]) }
    assert_raises(Schedule::Error) { @editor.rearrange([ started, other ]) }
    assert ScheduleBlock.exists?(started.id)
  end
end
