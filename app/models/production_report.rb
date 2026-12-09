# the production manager's monthly production outputs sheet, kept by the app (Slice 15).
#
#   year = ProductionReport::Year.new(2026)
#   year.months                       # Month objects, January to December
#   year.months.first.total_g(line)   # kg made on the line that month (in grams)
#   year.months.first.average_g(line) # per day the line ran (days with output)
module ProductionReport
  # Line colours on charts: the planner's fruit colours (Daz, 4 Dec 2026),
  # checked for colour-blind separation. Combined and site totals are blueberry.
  LINE_COLOURS = %w[ avocado raspberry mandarin blackcurrant ].freeze
  TOTAL_COLOUR = "blueberry"

  def self.lines = Line.active.ordered.to_a

  def self.colour_for(line, lines = self.lines) = LINE_COLOURS[lines.index(line).to_i % LINE_COLOURS.size]
end
