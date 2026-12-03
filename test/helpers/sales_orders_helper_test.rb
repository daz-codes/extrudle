require "test_helper"

class SalesOrdersHelperTest < ActionView::TestCase
  test "quantities are exact, never rounded, and always in kg" do
    assert_equal "12,345 kg", order_quantity(12_345_000)
    assert_equal "1,250,500 kg", order_quantity(1_250_500_000)
    assert_equal "750 kg", order_quantity(750_000)
    assert_equal "0.001 kg", order_quantity(1)
  end
end
