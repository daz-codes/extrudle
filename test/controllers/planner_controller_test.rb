require "test_helper"

class PlannerControllerTest < ActionDispatch::IntegrationTest
  include ScheduleTestHelper

  setup do
    travel_to at("2026-11-16 05:00")
    sign_in_as users(:office)
    @editor = Schedule::Editor.new(lines(:d1))
    @job = @editor.add_job(sales_order_lines(:bf_open_700), planned_g: 1_900_000, starts_at: at(MONDAY_6AM))
  end

  test "floor users are kept out" do
    sign_out
    sign_in_as users(:floor)
    get planner_path
    assert_redirected_to floor_root_path
  end

  test "shows every line's plan and the orders to plan, and the week's timelines" do
    get planner_path
    assert_response :success
    assert_select ".tab[aria-current=page]", text: "Plan"
    assert_select "ol[data-line-name=D1] #schedule_block_#{@job.id}", /SO-00001/
    assert_select "ol[data-line-name=D2]"
    assert_select "#unplanned_sales_order_line_#{sales_order_lines(:bf_open_700).id}", /8,100 kg to plan/

    get planner_path(view: "week")
    assert_select ".tab[aria-current=page]", text: "Week"
    assert_select ".timeline-row", 16 # header + 7 days, for each line
    assert_select ".timeline-block[style*='grid-column: 13 / 33']" # Mon 06:00–16:00
  end

  test "week parameter" do
    get planner_path(view: "week", week: "2026-11-23")
    assert_select ".tab[aria-current=page]", text: "Week"
    assert_select "p", /Week of Mon 23 Nov 2026/
    assert_select ".timeline-block", 0

    get planner_path(week: "nonsense")
    assert_response :success
  end

  test "print view lists each line like form 5.4.1.1" do
    sales_orders(:bf_open).update!(urgent: true)
    get planner_print_path
    assert_response :success
    assert_select "h1", /Line D1/
    assert_select "h1", /Line D2/
    assert_select "tr.print-urgent", /SO-00001/
    assert_select "td", text: ".250"
  end

  test "the print shows hours, week dates, delivery sites, anti-fog and the form's document control" do
    order = sales_orders(:bf_open)
    order.update!(required_on: Date.new(2026, 11, 30), required_week: true, delivery_site: order.customer.delivery_sites.create!(name: "Eastfield"))
    order.lines.first.product_spec.update_columns(antifog_bp: 200)
    Schedule::Editor.new(lines(:d1)).add_job(sales_order_lines(:bf_open_700), planned_g: 1_900_000, starts_at: Time.current.beginning_of_hour + 1.hour)

    get planner_print_path(line: "D1")
    assert_response :success
    assert_select "th", "Hours"
    assert_select "td", text: "10" # 1,900 kg at 190 kg/h
    assert_select "td", /Brightform Packaging Ltd Eastfield/
    assert_select "td", /Required w\/c 30\/11/
    assert_select "td", /Anti-fog 2%/
    form = Company.form("5.4.1.1") # the names come from the credentials, not the public repo
    assert_select "tfoot", /Written by #{form[:written_by]} · Authorised by #{form[:authorised_by]} · Issue no. 1 · Issue date 30-9-25/
  end
end
