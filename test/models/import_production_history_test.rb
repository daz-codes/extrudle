require "test_helper"

class ImportProductionHistoryTest < ActiveSupport::TestCase
  setup { Meter.seed_standard! }

  test "imports a day's output per line and each meter's kWh, and updates a day imported again" do
    csv = "Date,D1 (kg),D2 (kg),D1 (kWh),Total site (kWh),Combined\n02/11/2026,\"13,860\",12475,5676.72,11381,26335\n03/11/2026,0,,,,\n"
    import = Import.kind_class("production_history").new(csv)
    assert import.save, import.results.flat_map(&:errors).to_sentence
    assert_equal({ created: 2 }, import.counts)
    assert_includes import.warnings, "Column \"Combined\" isn't used and will be ignored"

    assert_equal 13_860_000, DailyOutput.find_by!(line: lines(:d1), day: Date.new(2026, 11, 2)).output_g
    assert_equal 0, DailyOutput.find_by!(line: lines(:d1), day: Date.new(2026, 11, 3)).output_g
    assert_nil DailyOutput.find_by(line: lines(:d2), day: Date.new(2026, 11, 3)), "a blank cell is left alone"
    assert_equal 5_676_720, MeterReading.find_by!(meter: Meter.find_by!(name: "D1"), day: Date.new(2026, 11, 2)).energy_wh

    again = Import.kind_class("production_history").new("Date,D1 (kg)\n02/11/2026,14000\n03/11/2026,0\n")
    assert again.save
    assert_equal({ updated: 1, unchanged: 1 }, again.counts)
    assert_equal 14_000_000, DailyOutput.find_by!(line: lines(:d1), day: Date.new(2026, 11, 2)).output_g
  end

  test "a bad row stops the whole import" do
    import = Import.kind_class("production_history").new("Date,D1 (kg)\n02/11/2026,12000\nnot a date,1\n")
    assert_not import.save
    assert_equal 0, DailyOutput.count
    assert_match "Date must be a date", import.results.last.errors.first
  end
end
