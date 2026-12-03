require "test_helper"

# Goods in with each bag weighed (PLAN.md §11 Q26).
class StockReceiptBagWeightsTest < ActiveSupport::TestCase
  setup do
    @line = purchase_order_lines(:albion_jade) # 1,100 kg on a sent PO
  end

  def receipt(weights, **attributes)
    Stock::Receipt.new(purchase_order_line: @line, bag_weights: weights, **attributes)
  end

  test "each bag becomes a lot of its own weight, and the delivery is their total" do
    receiving = receipt([ "500", "", "487.5", " 112 " ], first_bag_no: "939")
    assert receiving.save, receiving.errors.full_messages.to_sentence
    assert_equal [ 500_000, 487_500, 112_000 ], receiving.lots.map(&:initial_g)
    assert_equal [ 500_000, 487_500, 112_000 ], receiving.lots.map(&:quantity_g)
    assert_equal %w[ 939 940 941 ], receiving.lots.map(&:bag_no)
    assert_equal [ 3, 1_099_500 ], [ receiving.bags, receiving.quantity_g ]
  end

  test "says which bag isn't a weight" do
    receiving = receipt([ "500", "abc", "0" ])
    assert_not receiving.save
    assert_includes receiving.errors.full_messages, "Bag 2: abc isn't a weight in kg"
    assert_includes receiving.errors.full_messages, "Bag 3 must weigh more than 0 kg"
  end

  test "asks for the bag weights when none are entered" do
    receiving = receipt([ "", "" ])
    assert_not receiving.save
    assert_equal [ "Enter the weight of each bag" ], receiving.errors.full_messages
  end

  test "without bag weights a total is still split evenly (imports and opening stock)" do
    receiving = Stock::Receipt.new(purchase_order_line: @line, quantity: "1000", bags: 3)
    assert receiving.save
    assert_equal [ 333_334, 333_333, 333_333 ], receiving.lots.map(&:initial_g)
  end
end
