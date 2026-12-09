require "test_helper"

class RunPausesControllerTest < ActionDispatch::IntegrationTest
  include ScheduleTestHelper
  include MaterialTestHelper

  test "the floor pauses a running job from the floor page" do
    travel_to at("2026-11-16 05:00")
    job = Schedule::Editor.new(lines(:d1)).add_job(sales_order_lines(:bf_open_700), planned_g: 1_900_000, starts_at: at(MONDAY_6AM))
    travel_to at("2026-11-16 07:00")
    start = ProductionRun::Start.new(schedule_block: job, started_at: at(MONDAY_6AM))
    assert start.save
    run = start.run
    load_bag(run, bag(materials(:jade)))
    add_reels(run, 500)

    sign_in_as users(:floor)
    get floor_root_path
    assert_select "a[href=?]", new_production_run_pause_path(run), text: "Pause job"
    assert_select "a", text: "Extruder stopped", count: 0

    get new_production_run_pause_path(run)
    assert_response :success
    post production_run_pause_path(run), params: { pause: { at: "2026-11-16T07:00", reason: "Urgent job" } }
    assert_redirected_to floor_root_path
    assert_match "is paused with 500 kg made", flash[:notice]
    assert run.reload.paused?
  end
end
