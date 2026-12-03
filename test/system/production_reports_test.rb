require "application_system_test_case"

class ProductionReportsTest < ApplicationSystemTestCase
  setup do
    Meter.seed_standard!
    DailyOutput.create!(line: lines(:d1), day: Date.new(2026, 11, 2), output_g: 13_860_000)
  end

  test "readings typed in save as they go and show on the month's report" do
    sign_in users(:office)
    visit meter_readings_path(day: "2026-11-02")
    fill_in "D1", with: "5676.72\n"
    within("#reading_meter_#{Meter.find_by!(name: "D1").id}") { assert_text "Saved: 5676.72 kWh" }

    click_on "Production output"
    wait_for_turbo
    within("#day_2026-11-02") { assert_text "5,676.7" }
    assert_selector "figure svg path"
    find("summary", text: "Show the figures", match: :first).click
    assert_selector "td", text: "13,860"
  end
end
