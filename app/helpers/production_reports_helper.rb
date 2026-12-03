module ProductionReportsHelper
  # A whole number of kg, for report tables: "362,706".
  def report_kg(grams) = grams ? number_with_delimiter((grams + 500) / 1_000) : "—"

  def report_kwh(wh) = wh ? number_with_delimiter((BigDecimal(wh) / MeterReading::WH_PER_KWH).round(1).to_s("F").delete_suffix(".0")) : "—"

  def kwh_per_kg_text(value) = value ? number_with_precision(value, precision: 3) : "—"

  # One series per line, in its fruit colour.
  def line_series(lines, &values)
    lines.map { |line| LineChart::Series.new(name: line.name, colour: ProductionReport.colour_for(line, lines), values: values.(line)) }
  end
end
