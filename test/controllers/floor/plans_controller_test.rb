require "test_helper"

# The floor's next few days, and swapping jobs (Daz, 4 Dec 2026, for the production manager).
class Floor::PlansControllerTest < ActionDispatch::IntegrationTest
  include ScheduleTestHelper

  setup do
    travel_to at("2026-11-16 05:00")
    editor = Schedule::Editor.new(lines(:d1))
    @soon = editor.add_job(sales_order_lines(:bf_open_700), planned_g: 1_900_000, starts_at: at(MONDAY_6AM), at_end: true)
    @other = editor.add(block("no_orders", 120, notes: "Spare"))
    @far = editor.add(block("planned_maintenance", 60, locked: true, starts_at: at("2026-11-25 10:00")))
    sign_in_as users(:floor)
  end

  test "the Floor page is the next 5 days of each line" do
    get floor_plan_path
    assert_redirected_to floor_root_path
    get floor_root_path
    assert_response :success
    assert_select "##{ActionView::RecordIdentifier.dom_id(@soon, :floor)}", /BF-700-250/
    assert_select "##{ActionView::RecordIdentifier.dom_id(@far, :floor)}", 0, "beyond 5 days"
    assert_select "h2", "Line D2"
  end

  test "a swap that keeps everything in time is saved and recorded" do
    patch move_floor_plan_path(id: @other.id, direction: "up")
    assert_redirected_to floor_root_path(anchor: ActionView::RecordIdentifier.dom_id(lines(:d1), :production))
    assert_equal [ @other.id, @soon.id ], lines(:d1).schedule_blocks.reload.ordered.reject(&:locked?).map(&:id)
    swap = FloorSwap.sole
    assert_equal [ users(:floor), "up", nil ], [ swap.user, swap.direction, swap.made_late ]
  end

  test "a swap that would make a job late asks first, and is recorded with what it made late" do
    sales_orders(:bf_open).update_columns(required_on: Date.new(2026, 11, 16)) # due by Monday night
    @other.update_columns(duration_minutes: 60 * 20)
    Schedule::Editor.new(lines(:d1)).reflow

    patch move_floor_plan_path(id: @other.id, direction: "up")
    assert_response :success
    assert_select "h1", /would make a job late/
    assert_select "li", /SO-00001 .* late/
    assert_equal @soon.id, lines(:d1).schedule_blocks.reload.ordered.reject(&:locked?).first.id, "nothing moved yet"

    patch move_floor_plan_path(id: @other.id, direction: "up", confirm: "1")
    assert_equal @other.id, lines(:d1).schedule_blocks.reload.ordered.reject(&:locked?).first.id
    assert_match "SO-00001", FloorSwap.sole.made_late

    sign_in_as users(:office)
    get planner_path
    assert_select "#floor-swaps-heading", "Changes from the floor this week"
  end
end
