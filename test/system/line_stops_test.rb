require "application_system_test_case"

class LineStopsTest < ApplicationSystemTestCase
  include ScheduleTestHelper

  test "an operator records a breakdown and the restart from the floor" do
    planned_job(starts_at: Time.current.beginning_of_hour - 6.hours)
    sign_in users(:floor)

    click_on "Line D1 extruder stopped"
    fill_in "What happened", with: "Screen changer blocked"
    click_on "Record stop"
    assert_text "Line D1 is recorded as stopped"
    within("#production_line_#{lines(:d1).id}") { assert_text "Extruder stopped since" }

    click_on "Running again"
    wait_for_turbo
    click_on "Running again"
    assert_text "Line D1 is running again. 30m of unplanned maintenance went on the plan"
    assert_equal 1, ScheduleBlock.live.where(line: lines(:d1), kind: "unplanned_maintenance").count
    within("#production_line_#{lines(:d1).id}") { assert_link "Line D1 extruder stopped" }
  end
end
