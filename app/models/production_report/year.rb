# A year of output: twelve months sharing one lookup of reels and imports.
class ProductionReport::Year
  attr_reader :year

  def initialize(year)
    @year = year
  end

  def output = @output ||= ProductionOutput.new(Date.new(year, 1, 1), Date.new(year, 12, 31))

  def months = @months ||= (1..12).map { ProductionReport::Month.new(year, _1, output:) }

  def lines = @lines ||= ProductionReport.lines

  def total_g(line) = months.sum { _1.total_g(line) }
  def combined_total_g = months.sum(&:combined_total_g)

  # Years with any output, for the year picker.
  def self.available
    first = [ DailyOutput.minimum(:day), Reel.minimum(:produced_at)&.then { ProductionDay.for(_1) } ].compact.min
    current = ProductionDay.for(Time.current).year
    first ? (first.year..current).to_a.reverse : [ current ]
  end
end
