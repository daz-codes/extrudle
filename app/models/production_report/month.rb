# One month of output, per line and day, with the meter readings.
class ProductionReport::Month
  attr_reader :first_day

  def initialize(year, month, output: nil)
    @first_day = Date.new(year, month, 1)
    @output = output
  end

  def year = first_day.year
  def month = first_day.month
  def last_day = first_day.end_of_month
  def days = (first_day..last_day).to_a
  def to_param = first_day.strftime("%Y-%m")
  def name = first_day.strftime("%B %Y")
  def short_name = first_day.strftime("%b")

  def lines = @lines ||= ProductionReport.lines

  def output = @output ||= ProductionOutput.new(first_day, last_day)

  def grams(line, day) = output.grams(line, day)
  def combined_g(day) = lines.sum { grams(_1, day) }

  def total_g(line) = days.sum { grams(line, _1) }
  def combined_total_g = lines.sum { total_g(_1) }

  # Days the line made something: the production manager's average leaves out days it was off.
  def running_days(line) = days.count { grams(line, _1).positive? }

  # The share of the month's days so far that the line ran, as a whole percent
  # (nil for a month still to come). Shows whether a low month was a line
  # standing (few days) or running slowly (a low average).
  def running_percent(line)
    elapsed = days.count { _1 <= ProductionDay.for(Time.current) }
    elapsed.zero? ? nil : (running_days(line) * 100 + elapsed / 2) / elapsed
  end

  # Average per running day, rounded to the gram.
  def average_g(line)
    running = running_days(line)
    running.zero? ? nil : (total_g(line) + running / 2) / running
  end

  # Meter readings -----------------------------------------------------------

  def meters = @meters ||= Meter.active.ordered.to_a

  def readings
    @readings ||= MeterReading.where(day: first_day..last_day).pluck(:meter_id, :day, :energy_wh).to_h { [ [ _1, _2 ], _3 ] }
  end

  def energy_wh(meter, day) = readings[[ meter.id, day ]]
  def energy_total_wh(meter) = days.sum { energy_wh(meter, _1).to_i }

  # kWh per kg made, from every meter on the line (its own and its
  # crystalliser; Q105), over the days that have both readings and output.
  # nil if there aren't any.
  def kwh_per_kg(line, day = nil)
    line_meters = meters.select { _1.line_id == line.id }
    return nil if line_meters.empty?

    counted = (day ? [ day ] : days).select { |d| grams(line, d).positive? && line_meters.all? { energy_wh(_1, d) } }
    grams = counted.sum { grams(line, _1) }
    return nil if grams.zero?

    BigDecimal(counted.sum { |d| line_meters.sum { energy_wh(_1, d) } }) / grams # Wh per g = kWh per kg
  end
end
