# The geometry of a line chart drawn as SVG on the server (Slice 15), so charts
# work on floor computers with no internet and need no chart library.
# Values are integers (grams, watt-hours); `scale` turns them into the unit on
# the axis (kg, kWh). nil is a gap in the line.
#
#   chart = LineChart.new(labels: %w[ Jan Feb ], scale: 1_000,
#                         series: [ LineChart::Series.new(name: "D1", colour: "avocado", values: [ 333_270_000, nil ]) ])
#   chart.path(chart.series.first)   # => "M72.0 …"
class LineChart
  Series = Data.define(:name, :colour, :values)
  Point = Data.define(:x, :y, :label, :value)

  WIDTH = 720
  HEIGHT = 274
  LEFT = 76
  RIGHT = 92
  TOP = 30
  BOTTOM = 32
  LABEL_GAP = 16

  attr_reader :labels, :series, :scale

  def initialize(labels:, series:, scale:)
    @labels, @series, @scale = labels, series, scale
  end

  def plot_width = WIDTH - LEFT - RIGHT
  def plot_height = HEIGHT - TOP - BOTTOM
  def bottom = TOP + plot_height
  def right = LEFT + plot_width

  # The axis top in display units, rounded up to 1, 2, 2.5 or 5 × a power of ten.
  def axis_max
    @axis_max ||= begin
      top = Rational(series.flat_map(&:values).compact.max.to_i, scale)
      if top <= 0
        1r
      else
        power = Rational(10)**Math.log10(top).floor
        [ 1, 2, 5r / 2, 5, 10 ].map { _1 * power }.find { _1 >= top }
      end
    end
  end

  def ticks = (0..4).map { axis_max * _1 / 4r }

  def x(index) = labels.size == 1 ? LEFT + plot_width / 2.0 : LEFT + index * plot_width.fdiv(labels.size - 1)
  def y(value) = (bottom - Rational(value, scale) / axis_max * plot_height).to_f
  def tick_y(tick) = (bottom - tick / axis_max * plot_height).to_f

  # "250,000" or "0.25": as many decimals as the step needs.
  def tick_label(tick)
    places = (axis_max / 4).denominator == 1 ? 0 : [ -Math.log10(axis_max / 4).floor + 1, 0 ].max
    rounded = BigDecimal(tick, 12).round(places)
    ActiveSupport::NumberHelper.number_to_delimited(places.zero? ? rounded.to_i.to_s : rounded.to_s("F").sub(/\.?0+\z/, ""))
  end

  def points(one)
    one.values.each_with_index.filter_map { |value, index| Point.new(x(index).round(1), y(value).round(1), labels[index], value) if value }
  end

  # Straight segments, broken where a value is missing.
  def path(one)
    pen_up = true
    one.values.each_with_index.filter_map do |value, index|
      if value.nil?
        pen_up = true
        next
      end
      command = pen_up ? "M" : "L"
      pen_up = false
      "#{command}#{x(index).round(1)} #{y(value).round(1)}"
    end.join(" ")
  end

  # Where each series' name goes at the end of its line, nudged apart so two
  # lines ending close together don't overlap.
  def end_labels
    placed = series.filter_map { |one| (last = points(one).last) && [ one, last.y ] }.sort_by(&:last)
    placed.each_cons(2) { |above, below| below[1] = [ below[1], above[1] + LABEL_GAP ].max }
    placed.map { |one, label_y| [ one, (points(one).last.x + 10).round(1), label_y.clamp(TOP, bottom).round(1) ] }
  end
end
