# Money is stored as integer minor units (pence/cents) plus a currency code.
# No exchange-rate maths in the MVP.
module Money
  CURRENCIES = { "GBP" => "£", "EUR" => "€", "USD" => "$" }.freeze

  class InvalidInput < ArgumentError; end

  module_function

  # Money.parse("1,234.56") #=> 123_456
  def parse(input)
    return nil if input.nil? || input.to_s.strip.empty?

    DecimalInput.to_scaled_integer(input, 100)
  rescue DecimalInput::Invalid
    raise InvalidInput, "#{input.inspect} is not a valid amount"
  end

  def symbol(currency)
    CURRENCIES.fetch(currency.to_s.upcase) { raise ArgumentError, "unsupported currency #{currency.inspect}" }
  end

  def to_major(cents)
    BigDecimal(cents) / 100
  end

  # Prices per tonne are in mills, thousandths of the currency unit (3 decimal
  # places, e.g. £1,234.567/t; Daz, 4 Dec 2026). 1p = 10 mills.
  MILLS = 1_000
  MILLS_PER_TONNE_TO_CENTS = Weight::GRAMS_PER_TONNE * (MILLS / 100)

  # grams × mills per tonne, in pence/cents, rounded half up. Integer maths only.
  def cents_for(grams, mills_per_tonne)
    (grams * mills_per_tonne + MILLS_PER_TONNE_TO_CENTS / 2) / MILLS_PER_TONNE_TO_CENTS
  end
end
