require "application_system_test_case"

class PlannerTest < ApplicationSystemTestCase
  include ScheduleTestHelper

  setup do
    travel_to at("2026-11-16 05:00")
    sign_in users(:office)
  end

  teardown { travel_back }

  test "plan two orders in date order, add a block, reorder it and remove it" do
    click_on "Planner"
    assert_selector ".tab[aria-current=page]", text: "Plan"
    within("ol[data-line-name=D1]") { assert_text "Nothing planned on line D1" }

    within "#unplanned_sales_order_line_#{sales_order_lines(:bf_open_700).id}" do
      fill_in "Planned kg", with: "1900"
      click_on "Add to D1"
    end
    assert_text "Added SO-00001 BF-700-250 to line D1"
    within("ol[data-line-name=D1]") { assert_text "SO-00001" }

    # SO-00002 is due sooner, so it goes in ahead of SO-00001.
    within "#unplanned_sales_order_line_#{sales_order_lines(:bf_overdue_700).id}" do
      click_on "Add to D1"
    end
    assert_text "Added SO-00002 BF-700-250 to line D1"
    assert_selector "ol[data-line-name=D1] li:first-child", text: "SO-00002"
    assert_selector "ol[data-line-name=D1] li:nth-child(2)", text: "SO-00001"

    find("summary", text: "Add a block").click # in the plan box at the top
    within("details[open]") do
      choose "No orders"
      fill_in "Hours", with: "2"
      click_on "Add block"
    end
    assert_text "Added No orders to line D1"
    assert_selector "ol[data-line-name=D1] li:last-child", text: "No orders"

    click_on "Move No orders earlier"
    assert_selector "ol[data-line-name=D1] li:nth-child(2)", text: "No orders"
    assert_selector "ol[data-line-name=D1] li:last-child", text: "SO-00001"

    click_on "Edit No orders"
    accept_confirm { click_on "Remove from plan" }
    assert_text "Removed No orders from line D1"
    assert_no_selector "#planner_board li", text: "No orders"
  end
end
