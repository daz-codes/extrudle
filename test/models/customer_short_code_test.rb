require "test_helper"

# Customer short codes start their specs' SKUs (KFP-700-250).
class CustomerShortCodeTest < ActiveSupport::TestCase
  test "guesses a short code from the name" do
    {
      "KFP Packaging Limited" => "KFP",
      "Cartwell Ltd" => "CHA",
      "Northern Falcon Plastics" => "BF",
      "K & R Associates Ltd" => "BM",
      "Sandown Aylesham Ltd" => "SA",
      "QRT-2000 Ltd" => "DMD"
    }.each { |name, code| assert_equal code, Customer.guess_short_code(name), name }
    assert_equal "", Customer.guess_short_code("")
  end

  test "short code is upper case letters and numbers, up to 6" do
    customer = customers(:brightform)
    customer.update!(short_code: " bf ")
    assert_equal "BF", customer.short_code

    [ "AB-1", "ABCDEFG" ].each do |bad|
      customer.short_code = bad
      assert_not customer.valid?, bad
      assert customer.errors.include?(:short_code)
    end

    customer.short_code = "  "
    assert customer.valid?
    assert_nil customer.short_code
  end

  test "the SKU prefix is the short code, else guessed from the name" do
    customer = customers(:brightform)
    assert_equal "BRI", customer.sku_prefix
    customer.short_code = "BF"
    assert_equal "BF", customer.sku_prefix
  end
end
