# Grouped columns drawn as SVG on the server (Slice 15): one group per label,
# one column per series, sharing LineChart's axis. Columns are at most 24px
# wide with a 2px gap between neighbours and a 4px rounded top, square at the
# baseline. nil draws nothing.
class BarChart < LineChart
  Bar = Data.define(:series, :x, :y, :width, :height, :label, :value) do
    # A rounded top (4px, less on a very short bar), square at the baseline.
    def path
      r = [ 4, width / 2, height ].min.round(1)
      base = (y + height).round(1)
      right = (x + width).round(1)
      "M#{x} #{base} V#{(y + r).round(1)} Q#{x} #{y} #{(x + r).round(1)} #{y} H#{(right - r).round(1)} Q#{right} #{y} #{right} #{(y + r).round(1)} V#{base} Z"
    end
  end

  MAX_BAR = 24
  GAP = 2

  def initialize(labels:, series:, scale:, axis_max: nil)
    super(labels:, series:, scale:)
    @axis_max = Rational(axis_max) if axis_max
  end

  def group_width = plot_width.fdiv(labels.size)
  def x(index) = LEFT + (index + 0.5) * group_width

  def bar_width = [ MAX_BAR, (group_width * 0.7 - GAP * (series.size - 1)) / series.size ].min.round(1)

  def bars
    group = bar_width * series.size + GAP * (series.size - 1)
    labels.each_with_index.flat_map do |label, index|
      left = x(index) - group / 2
      series.each_with_index.filter_map do |one, n|
        value = one.values[index] or next
        top = y(value).round(1)
        Bar.new(one, (left + n * (bar_width + GAP)).round(1), top, bar_width, (bottom - top).round(1), label, value)
      end
    end
  end

  def end_labels = []
end
