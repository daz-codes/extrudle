require "test_helper"

class PlannerListTest < ActionDispatch::IntegrationTest
  include ScheduleTestHelper

  setup do
    travel_to at("2026-11-16 05:00")
    sign_in_as users(:office)
    @job = Schedule::Editor.new(lines(:d1)).add_job(sales_order_lines(:bf_open_700), planned_g: 1_900_000, starts_at: at(MONDAY_6AM))
  end

  test "the Plan view lists both lines side by side, like form 5.4.1.1" do
    get planner_path
    assert_response :success
    assert_select "#planner_board h2", "Line D1"
    assert_select "#planner_board h2", "Line D2"
    assert_select "ol[data-line-name=D1] li##{ActionView::RecordIdentifier.dom_id(@job)}" do
      assert_select "p", /Brightform/
      assert_select "li.plan-figure", "250 µm"
      assert_select "p", /Dia rolls|Max roll on side/ # the dispatch notes, with no label
      assert_select "p", text: /Dispatch/, count: 0
    end

    get planner_path(view: "week")
    assert_select "h2", "Line D1 this week"
    assert_select "h2", "Line D2 this week"
  end

  test "cards show a job in progress, done, late or planned, with the job's colour, if any, down the left" do
    sales_orders(:bf_overdue).update_columns(required_on: Date.new(2026, 11, 13)) # before the plan starts
    late = Schedule::Editor.new(lines(:d2)).add_job(sales_order_lines(:bf_overdue_700), planned_g: 1_900_000, starts_at: at(MONDAY_6AM))
    Schedule::Editor.new(lines(:d1)).update(@job, colour: "cherry")
    get planner_path
    assert_select "li##{ActionView::RecordIdentifier.dom_id(@job)}.plan-card-planned[style*='--color-cherry']"
    assert_select "li##{ActionView::RecordIdentifier.dom_id(late)}.plan-card-late"
    assert_select "li##{ActionView::RecordIdentifier.dom_id(late)}[style]", 0, "no colour unless picked"

    start = ProductionRun::Start.new(schedule_block: @job, started_at: at("2026-11-16 05:00"))
    assert start.save, start.errors.full_messages.to_sentence
    get planner_path
    assert_select "li##{ActionView::RecordIdentifier.dom_id(@job)}.plan-card-running", /In progress/
    start.run.update_columns(status: "finished")
    get planner_path
    assert_select "li##{ActionView::RecordIdentifier.dom_id(@job)}.plan-card-done .plan-tag", /Done/
    assert_select "li##{ActionView::RecordIdentifier.dom_id(@job)} .plan-tag", text: /Required/, count: 0
  end

  test "jobs finished before this week aren't listed" do
    start = ProductionRun::Start.new(schedule_block: @job, started_at: at("2026-11-16 05:00"))
    assert start.save
    start.run.update_columns(status: "finished")
    travel_to at("2026-11-24 10:00") # the next week
    sign_in_as users(:office)
    get planner_path
    assert_select "li##{ActionView::RecordIdentifier.dom_id(@job)}", 0
    assert_select "li", /1 finished before this week, not shown/
  end

  test "the live plan says it's read only while a draft is open" do
    PlanDraft.start!
    get planner_path(plan: "live")
    assert_select "p", /Read only:.*go back to the draft/m
    assert_select ".plan-card-draggable", 0
  end

  test "move a job to the other line" do
    patch place_schedule_block_path(@job), params: { line_id: lines(:d2).id, view: "list" }, as: :turbo_stream
    assert_response :success
    assert_equal lines(:d2), @job.reload.line
    assert_match "moved to line D2", response.body
  end

  test "an order is added to the line whose button was pressed" do
    post schedule_blocks_path, params: { sales_order_line_id: sales_order_lines(:bf_overdue_700).id, line_id: lines(:d2).id, planned_kg: "500" }
    assert lines(:d2).schedule_blocks.jobs.exists?(sales_order_line: sales_order_lines(:bf_overdue_700))
  end
end
