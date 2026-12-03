require "test_helper"

class ProductSpecSkuTest < ActiveSupport::TestCase
  def suggest(customer: customers(:brightform), width: 700, micron: 250, spec: nil)
    ProductSpec::Sku.suggest(customer:, width_mm: width, thickness_micron: micron, spec:)
  end

  def new_spec(code:, customer: customers(:brightform), revision: 1)
    ProductSpec.create!(code:, revision:, customer:, width_mm: 700, thickness_micron: 250, max_diameter_mm: 1000)
  end

  test "customer prefix, width and thickness" do
    customers(:brightform).update!(short_code: "LVF")
    assert_equal "LVF-650-300", suggest(width: 650, micron: 300)
    assert_equal "STK-650-300", suggest(customer: nil, width: 650, micron: 300)
  end

  test "nothing without a width and thickness" do
    assert_nil suggest(width: nil)
    assert_nil suggest(micron: "")
    assert_nil suggest(width: 0)
  end

  test "adds -2, -3… when the SKU is taken, by any revision" do
    customers(:brightform).update!(short_code: "BF")
    assert_equal "BF-700-250-2", suggest, "BF-700-250 is a fixture"
    new_spec(code: "BF-700-250-2", revision: 2)
    assert_equal "BF-700-250-3", suggest
  end

  test "a saved spec doesn't clash with its own SKU" do
    customers(:brightform).update!(short_code: "BF")
    spec = product_specs(:bf_700)
    assert_equal "BF-700-250", suggest(spec:)
  end

  test "a new spec saved without a SKU gets the suggestion" do
    customers(:brightform).update!(short_code: "BF")
    spec = ProductSpec.create!(customer: customers(:brightform), width_mm: 610, thickness_micron: 300, max_diameter_mm: 1000)
    assert_equal "BF-610-300", spec.code

    blank = ProductSpec.new(customer: customers(:brightform), max_diameter_mm: 1000)
    assert_not blank.valid?
    assert blank.errors.include?(:code)
  end
end
