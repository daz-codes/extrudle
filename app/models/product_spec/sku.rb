# Suggests a SKU (the spec's `code`) from the form: the customer's short code,
# the width in mm and the thickness in microns, "LVF-700-250", as on today's
# codes. Stock specs start STK. If it's taken by another spec (any revision),
# -2, -3… is added. The office can type over it.
class ProductSpec::Sku
  STOCK_PREFIX = "STK".freeze

  def self.suggest(customer:, width_mm:, thickness_micron:, spec: nil)
    width = width_mm.to_i
    micron = thickness_micron.to_i
    return if width <= 0 || micron <= 0

    prefix = customer ? customer.sku_prefix : STOCK_PREFIX
    base = [ prefix.presence, width, micron ].compact.join("-")
    taken = ProductSpec.where("code = :base OR code LIKE :like", base:, like: "#{base}-%")
    taken = taken.where.not(code: spec.code_in_database) if spec&.persisted?
    taken = taken.distinct.pluck(:code)
    return base unless taken.include?(base)

    (2..).each { |n| return "#{base}-#{n}" unless taken.include?("#{base}-#{n}") }
  end
end
