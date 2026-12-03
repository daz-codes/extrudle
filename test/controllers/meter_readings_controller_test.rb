require "test_helper"

class MeterReadingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Meter.seed_standard!
    @meter = Meter.find_by!(name: "D1")
  end

  test "the floor enters a day's readings, each saved as it's typed" do
    sign_in_as users(:floor)
    get meter_readings_path(day: "2026-11-02")
    assert_response :success
    assert_select "label", "Total site"

    put meter_readings_path, params: { day: "2026-11-02", meter_id: @meter.id, kwh: "5,676.72" }, as: :json
    assert_response :success
    assert_equal "Saved: 5676.72 kWh", response.parsed_body["message"]
    assert_equal [ 5_676_720, users(:floor) ], MeterReading.find_by!(meter: @meter, day: Date.new(2026, 11, 2)).then { [ _1.energy_wh, _1.user ] }

    put meter_readings_path, params: { day: "2026-11-02", meter_id: @meter.id, kwh: "lots" }, as: :json
    assert_response :unprocessable_content
    assert_equal "Not saved: reading is not a number", response.parsed_body["error"]

    put meter_readings_path, params: { day: "2026-11-02", meter_id: @meter.id, kwh: "" }, as: :json
    assert_response :success
    assert_not MeterReading.exists?(meter: @meter)
  end
end
