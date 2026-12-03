module ApplicationHelper
  # 1_250_500 g => "1,250.5 kg"
  def kg(grams, precision: 1)
    return "—" if grams.nil?
    "#{number_with_precision(Weight.to_kg(grams), precision: precision, delimiter: ',', strip_insignificant_zeros: true)} kg"
  end

  # A green tick, read out as "Yes" (or the label given).
  def check_mark(label = "Yes", class: "size-6")
    tag.svg(tag.path(d: "M4.5 12.75l6 6 9-13.5", "stroke-linecap" => "round", "stroke-linejoin" => "round"),
            xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", "stroke-width" => 3,
            class: "inline-block text-ok-700 #{binding.local_variable_get(:class)}", role: "img", aria: { label: })
  end

  # money(123_456, "GBP") => "£1,234.56"
  def money(cents, currency)
    return "—" if cents.nil?
    number_to_currency(Money.to_major(cents), unit: Money.symbol(currency), precision: 2)
  end

  # A price per tonne in mills, to 3 places: price_per_tonne(1_234_567, "GBP") => "£1,234.567"
  def price_per_tonne(mills, currency)
    return "—" if mills.nil?
    number_to_currency(BigDecimal(mills) / Money::MILLS, unit: Money.symbol(currency), precision: 3)
  end

  def nav_link(label, path, active: current_page?(path))
    link_to label, path, class: "nav-link", aria: { current: (active ? "page" : nil) }
  end
end
