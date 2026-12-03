require "test_helper"

class LineStopsControllerTest < ActionDispatch::IntegrationTest
  include ScheduleTestHelper

  setup do
    travel_to at("2026-11-21 01:00")
    planned_job(starts_at: at("2026-11-20 06:00"))
    sign_in_as users(:floor)
  end

  test "the floor records a stop and when it's running again, and the planner sees it" do
    get floor_root_path
    assert_select "a[href=?]", new_line_stop_path(line_id: lines(:d1).id), text: "Extruder stopped"

    post line_stops_path, params: { line_stop: { line_id: lines(:d1).id, stopped_at: "2026-11-21T00:40", reason: "Power cut" } }
    assert_redirected_to floor_root_path
    stop = LineStop.sole
    assert_equal [ at("2026-11-21 00:40"), users(:floor), "Power cut" ], [ stop.stopped_at, stop.stopped_by, stop.reason ]

    follow_redirect!
    assert_select "[role=status] p", /Extruder stopped since Sat 21 Nov 00:40/
    assert_select "a[href=?]", restart_line_stop_path(stop), text: "Running again"

    patch restart_line_stop_path(stop), params: { line_stop: { restarted_at: "2026-11-21T00:30" } }
    assert_response :unprocessable_content
    assert stop.reload.open?

    patch restart_line_stop_path(stop), params: { line_stop: { restarted_at: "2026-11-21T00:55" } }
    assert_redirected_to floor_root_path
    assert_equal [ at("2026-11-21 00:55"), users(:floor) ], [ stop.reload.restarted_at, stop.restarted_by ]
    assert_equal 30, stop.schedule_block.duration_minutes

    sign_in_as users(:office)
    get planner_path(line: "D1", week: "2026-11-16")
    assert_select "#stops-heading", "Extruder stops this week"
    assert_select "##{ActionView::RecordIdentifier.dom_id(stop)}", /stopped Sat 21 Nov 00:40 – 00:55: Power cut/
  end

  test "a second stop on a line that's already stopped is refused" do
    LineStop.create!(line: lines(:d1), stopped_at: at("2026-11-21 00:40"))
    post line_stops_path, params: { line_stop: { line_id: lines(:d1).id, stopped_at: "2026-11-21T00:50" } }
    assert_response :unprocessable_content
    assert_equal 1, LineStop.count
  end
end
