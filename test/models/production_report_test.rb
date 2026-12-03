require "test_helper"

class ProductionReportTest < ActiveSupport::TestCase
  include ScheduleTestHelper
  include MaterialTestHelper

  test "a production day starts at the day shift (06:00 UK), across the clock change" do
    assert_equal Date.new(2026, 12, 3), ProductionDay.for(Time.zone.parse("2026-12-04 05:59"))
    assert_equal Date.new(2026, 12, 4), ProductionDay.for(Time.zone.parse("2026-12-04 06:00"))
    range = ProductionDay.range(Date.new(2026, 3, 28)) # clocks go forward at 01:00 on the 29th, during this day
    assert_equal [ "06:00", "06:00" ], [ range.begin.strftime("%H:%M"), range.end.strftime("%H:%M") ]
    assert_equal 23.hours, range.end - range.begin
  end

  test "output is the reels by production day, or the imported figure for a day without reels" do
    travel_to Time.zone.parse("2026-11-16 05:00")
    run = start_run
    run.reels.create!(weight_kg: "1000", produced_at: Time.zone.parse("2026-11-16 05:30")) # night shift: Sunday's day
    run.reels.create!(weight_kg: "900", produced_at: Time.zone.parse("2026-11-16 06:30"))
    DailyOutput.create!(line: lines(:d1), day: Date.new(2026, 11, 15), output_g: 12_000_000) # the reels win
    DailyOutput.create!(line: lines(:d1), day: Date.new(2026, 11, 14), output_g: 11_000_000)

    output = ProductionOutput.new(Date.new(2026, 11, 1), Date.new(2026, 11, 30))
    assert_equal [ 11_000_000, 1_000_000, 900_000 ], (14..16).map { output.grams(lines(:d1), Date.new(2026, 11, _1)) }
    assert_equal 0, output.grams(lines(:d2), Date.new(2026, 11, 16))
  end

  test "a month totals each line and averages over the days it ran" do
    { 1 => 12_000_000, 2 => 0, 3 => 13_000_001 }.each { |d, g| DailyOutput.create!(line: lines(:d1), day: Date.new(2026, 10, d), output_g: g) }
    DailyOutput.create!(line: lines(:d2), day: Date.new(2026, 10, 1), output_g: 9_000_000)

    month = ProductionReport::Month.new(2026, 10)
    assert_equal [ 25_000_001, 9_000_000, 34_000_001 ], [ month.total_g(lines(:d1)), month.total_g(lines(:d2)), month.combined_total_g ]
    assert_equal [ 2, 12_500_001 ], [ month.running_days(lines(:d1)), month.average_g(lines(:d1)) ]
    assert_nil ProductionReport::Month.new(2026, 9).average_g(lines(:d1))

    year = ProductionReport::Year.new(2026)
    assert_equal 25_000_001, year.total_g(lines(:d1))
    assert_includes ProductionReport::Year.available, 2026
  end

  test "days running is the share of the month's days so far with output" do
    travel_to Time.zone.parse("2026-10-04 12:00") # 4 production days of October so far
    [ 1, 3 ].each { DailyOutput.create!(line: lines(:d1), day: Date.new(2026, 10, _1), output_g: 12_000_000) }
    DailyOutput.create!(line: lines(:d1), day: Date.new(2026, 10, 2), output_g: 0)
    assert_equal 50, ProductionReport::Month.new(2026, 10).running_percent(lines(:d1))
    assert_nil ProductionReport::Month.new(2026, 11).running_percent(lines(:d1))
  end

  test "bar charts group a column per series, capped at 24px with rounded tops" do
    chart = BarChart.new(labels: %w[ Jan Feb ], scale: 1, axis_max: 100,
                         series: [ LineChart::Series.new(name: "D1", colour: "avocado", values: [ 100, nil ]),
                                   LineChart::Series.new(name: "D2", colour: "raspberry", values: [ 50, 25 ]) ])
    assert_equal [ "0", "25", "50", "75", "100" ], chart.ticks.map { chart.tick_label(_1) }
    assert_equal 3, chart.bars.size, "no column for a missing value"
    jan_d1, jan_d2 = chart.bars.first(2)
    assert_equal 24, jan_d1.width
    assert_equal jan_d1.x + 24 + 2, jan_d2.x, "2px apart"
    assert_equal LineChart::TOP, jan_d1.y.round
    assert_match(/\AM\S+ \S+ V\S+ Q/, jan_d1.path)
  end

  test "kWh per kg counts every meter on the line over days with readings and output" do
    Meter.seed_standard!
    day = Date.new(2026, 10, 1)
    DailyOutput.create!(line: lines(:d1), day:, output_g: 10_000_000)
    MeterReading.create!(meter: Meter.find_by!(name: "D1"), day:, kwh: "5000")
    month = ProductionReport::Month.new(2026, 10)
    assert_nil month.kwh_per_kg(lines(:d1)), "the crystalliser reading is missing"

    MeterReading.create!(meter: Meter.find_by!(name: "D1 crystalliser"), day:, kwh: "1500.5")
    month = ProductionReport::Month.new(2026, 10)
    assert_equal BigDecimal("0.65005"), month.kwh_per_kg(lines(:d1))
    assert_equal BigDecimal("6500.5"), BigDecimal(month.energy_total_wh(Meter.find_by!(name: "D1")) + month.energy_total_wh(Meter.find_by!(name: "D1 crystalliser"))) / 1_000
  end

  test "meter readings are kWh to the watt-hour, one per meter per day, never for a day still to come" do
    meter = Meter.create!(name: "Test meter")
    assert_equal 5_676_720, MeterReading.create!(meter:, day: Date.new(2026, 11, 2), kwh: "5,676.72").energy_wh
    assert_not MeterReading.new(meter:, day: Date.new(2026, 11, 2), kwh: "1").valid?
    assert_not MeterReading.new(meter:, day: Date.current + 2, kwh: "1").valid?
    assert_not MeterReading.new(meter:, day: Date.new(2026, 11, 3), kwh: "1.0001").valid?
  end

  test "line charts scale to a round axis and leave gaps" do
    chart = LineChart.new(labels: %w[ Jan Feb Mar ], scale: 1_000,
                          series: [ LineChart::Series.new(name: "D1", colour: "avocado", values: [ 333_270_000, nil, 410_197_000 ]) ])
    assert_equal 500_000, chart.axis_max
    assert_equal [ "0", "125,000", "250,000", "375,000", "500,000" ], chart.ticks.map { chart.tick_label(_1) }
    assert_equal 2, chart.path(chart.series.first).count("M"), "a gap starts a new line"

    small = LineChart.new(labels: %w[ a b ], scale: 1_000, series: [ LineChart::Series.new(name: "D1", colour: "avocado", values: [ 470, 512 ]) ])
    assert_equal [ "0", "0.25", "0.5", "0.75", "1" ], small.ticks.map { small.tick_label(_1) }
  end
end
