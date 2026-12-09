require "test_helper"

# New order lines go straight on the plan (Daz, 4 Dec 2026).
class ScheduleAutoPlanTest < ActiveSupport::TestCase
  include ScheduleTestHelper

  setup do
    travel_to at("2026-11-16 05:00")
    @order = sales_orders(:bf_open)
    @first = Schedule::Editor.new(lines(:d1)).add(block("no_orders", 120), starts_at: at(MONDAY_6AM))
  end

  test "a new line goes on the back of the chosen line's queue" do
    order_line = @order.lines.create!(product_spec: product_specs(:bf_700), quantity: "1900")
    Schedule::AutoPlan.new(order_line, line: lines(:d1)).call
    job = order_line.schedule_blocks.sole
    assert_equal [ lines(:d1), 1_900_000 ], [ job.line, job.planned_g ]
    assert_equal [ @first.id, job.id ], lines(:d1).schedule_blocks.reload.ordered.map(&:id)
  end

  test "a new job goes in the latest place it still finishes by its required date, shunting the rest" do
    editor = Schedule::Editor.new(lines(:d1))
    long = editor.add(block("no_orders", 60 * 24 * 3, notes: "Three days")) # Mon 08:00 – Thu 08:00
    after = editor.add(block("planned_maintenance", 60))                   # Thu 08:00 – 09:00
    order = SalesOrder.create!(customer: customers(:brightform), required_on: Date.new(2026, 11, 18)) # due by Wednesday night
    order_line = order.lines.create!(product_spec: product_specs(:bf_700), quantity: "500")
    Schedule::AutoPlan.new(order_line, line: lines(:d1)).call
    job = order_line.schedule_blocks.sole
    assert_equal [ @first.id, job.id, long.id, after.id ], lines(:d1).schedule_blocks.reload.ordered.map(&:id),
                 "before the three days, as after them it would be late"
    assert_operator job.ends_at, :<=, order.deadline

    roomy = SalesOrder.create!(customer: customers(:brightform), required_on: Date.new(2026, 11, 26))
    roomy_line = roomy.lines.create!(product_spec: product_specs(:bf_700), quantity: "500")
    Schedule::AutoPlan.new(roomy_line, line: lines(:d1)).call
    assert_equal roomy_line.schedule_blocks.sole.id, lines(:d1).schedule_blocks.reload.ordered.last.id, "the back is in time"

    overdue = SalesOrder.create!(customer: customers(:brightform), required_on: Date.new(2026, 11, 10))
    overdue_line = overdue.lines.create!(product_spec: product_specs(:bf_700), quantity: "500")
    Schedule::AutoPlan.new(overdue_line, line: lines(:d1)).call
    assert_equal overdue_line.schedule_blocks.sole.id, lines(:d1).schedule_blocks.reload.ordered.first.id, "too late anywhere, so first"
  end

  test "without a choice it goes on the line whose queue finishes first" do
    assert_equal lines(:d2), Schedule::AutoPlan.suggested_line, "D2 has nothing planned"
    order_line = @order.lines.create!(product_spec: product_specs(:bf_700), quantity: "500")
    Schedule::AutoPlan.new(order_line).call
    assert_equal lines(:d2), order_line.schedule_blocks.sole.line
  end

  test "a changed quantity grows or shrinks its job, and a deleted line comes off the plan" do
    order_line = @order.lines.create!(product_spec: product_specs(:bf_700), quantity: "1900")
    Schedule::AutoPlan.new(order_line, line: lines(:d1)).call

    order_line.update!(quantity: "2500")
    Schedule::AutoPlan.new(order_line).call
    assert_equal [ 1_900_000, 600_000 ], order_line.schedule_blocks.order(:starts_at).map(&:planned_g), "the extra goes on its line"
    assert order_line.schedule_blocks.all? { _1.line == lines(:d1) }

    order_line.update!(quantity: "1000")
    Schedule::AutoPlan.new(order_line).call
    assert_equal [ 1_000_000 ], order_line.schedule_blocks.reload.map(&:planned_g)

    Schedule::AutoPlan.new(order_line).unplan
    assert_empty order_line.schedule_blocks.reload
  end

  test "a draft gets the job too, so publishing keeps it" do
    PlanDraft.start!
    order_line = @order.lines.create!(product_spec: product_specs(:bf_700), quantity: "500")
    Schedule::AutoPlan.new(order_line, line: lines(:d2)).call
    assert_equal 1, order_line.schedule_blocks.count
    assert_equal 1, PlanDraft.current.blocks.jobs.where(sales_order_line: order_line).count
  end
end
