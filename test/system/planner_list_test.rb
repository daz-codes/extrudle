require "application_system_test_case"

class PlannerListSystemTest < ApplicationSystemTestCase
  include ScheduleTestHelper

  setup do
    travel_to at("2026-11-16 05:00")
    @job = Schedule::Editor.new(lines(:d1)).add_job(sales_order_lines(:bf_open_700), planned_g: 1_900_000, starts_at: at(MONDAY_6AM))
    @gap = Schedule::Editor.new(lines(:d2)).add(block("no_orders", 120, notes: "Waiting"), starts_at: at(MONDAY_6AM))
    sign_in users(:office)
  end

  teardown { travel_back }

  test "drag a job from D1 onto D2" do
    visit planner_path
    wait_for_turbo
    handle = find("##{ActionView::RecordIdentifier.dom_id(@job)} p", match: :first)
    target = find("##{ActionView::RecordIdentifier.dom_id(@gap)}")
    pointer = page.driver.browser.action
    pointer.click_and_hold(handle.native).move_by(0, 10).perform
    pointer.move_to(target.native, 0, -target.native.size.height / 4).perform
    assert_selector "##{ActionView::RecordIdentifier.dom_id(@gap)}.drop-before"
    pointer.release.perform

    assert_text "moved to line D2"
    assert_equal lines(:d2), @job.reload.line
    assert_equal [ @job.id, @gap.id ], lines(:d2).schedule_blocks.reload.ordered.map(&:id)
  end

  test "drag a card by its body, not just the grip; clicking a link on it still opens it" do
    other = Schedule::Editor.new(lines(:d1)).add(block("planned_maintenance", 60, notes: "Screw check"))
    visit planner_path
    wait_for_turbo
    body = find("##{ActionView::RecordIdentifier.dom_id(other)} p", text: "Screw check")
    target = find("##{ActionView::RecordIdentifier.dom_id(@job)}")
    pointer = page.driver.browser.action
    pointer.click_and_hold(body.native).move_by(0, -10).perform
    pointer.move_to(target.native, 0, -target.native.size.height / 4).perform
    assert_selector "##{ActionView::RecordIdentifier.dom_id(@job)}.drop-before"
    pointer.release.perform

    assert_text "Planned maintenance now runs"
    assert_equal [ other.id, @job.id ], lines(:d1).schedule_blocks.reload.ordered.map(&:id)

    within("##{ActionView::RecordIdentifier.dom_id(@job)}") { click_on "SO-00001" }
    assert_current_path sales_order_path(sales_orders(:bf_open))
  end

  test "the Move to button does the same from the keyboard" do
    visit planner_path
    click_on "Move SO-00001 · BF-700-250 to line D2"
    assert_text "moved to line D2"
    assert_equal lines(:d2), @job.reload.line
  end
end
