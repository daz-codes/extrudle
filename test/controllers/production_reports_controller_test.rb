require "test_helper"

class ProductionReportsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Meter.seed_standard!
    DailyOutput.create!(line: lines(:d1), day: Date.new(2026, 11, 2), output_g: 13_860_000)
    MeterReading.create!(meter: Meter.find_by!(name: "D1"), day: Date.new(2026, 11, 2), kwh: "5676.72")
  end

  test "the year shows each line's months, charts and totals" do
    sign_in_as users(:office)
    get production_reports_path(year: 2026)
    assert_response :success
    assert_select "h1", "Production output 2026"
    assert_select "figure svg", 4
    assert_select "figure#running, figure[aria-labelledby=running-title] path", minimum: 1
    assert_select "tbody th a[href='#{production_report_path("2026-11")}']", "November 2026"
    assert_select "td", "13,860"
  end

  test "a month shows each day with the meter readings" do
    sign_in_as users(:office)
    get production_report_path("2026-11")
    assert_response :success
    assert_select "#day_2026-11-02 td", "13,860"
    assert_select "#day_2026-11-02 td", "5,676.7"
    get production_report_path("nonsense")
    assert_redirected_to production_reports_path
  end

  test "the floor can't see the reports" do
    sign_in_as users(:floor)
    get production_reports_path
    assert_redirected_to floor_root_path
  end
end
