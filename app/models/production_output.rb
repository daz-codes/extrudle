# Output per line per production day (Slice 15): the reels made that day, or
# for a day without reels in the app, the imported figure (DailyOutput).
#
#   output = ProductionOutput.new(Date.new(2026, 1, 1), Date.new(2026, 12, 31))
#   output.grams(line, date)      # => 13_327_000
#   output.days(line)             # => { date => grams } for days with output
class ProductionOutput
  attr_reader :from, :to

  def initialize(from, to)
    @from, @to = from, to
  end

  def grams(line, date) = by_line_day.fetch([ line.id, date ], 0)

  def days(line) = by_line_day.filter_map { |(line_id, date), g| [ date, g ] if line_id == line.id && g.positive? }.to_h

  private
    def by_line_day
      @by_line_day ||= imported.merge(from_reels)
    end

    def from_reels
      Reel.joins(:production_run).where(produced_at: ProductionDay.range(from, to))
          .pluck("production_runs.line_id", :produced_at, :weight_g)
          .each_with_object(Hash.new(0)) { |(line_id, at, g), totals| totals[[ line_id, ProductionDay.for(at) ]] += g }
    end

    def imported
      DailyOutput.where(day: from..to).pluck(:line_id, :day, :output_g).to_h { [ [ _1, _2 ], _3 ] }
    end
end
