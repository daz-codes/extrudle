require "test_helper"

# The goods received check (Slice 16c).
class GoodsReceiptTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup { travel_to Time.zone.parse("2026-11-25 10:00") } # lot codes carry the year
  teardown { travel_back }

  def receive(check, line: purchase_order_lines(:albion_jade), weights: [ "600", "500" ])
    Stock::Receipt.new(purchase_order_line: line, bag_weights: weights, goods_receipt: GoodsReceipt.new(check)).tap { _1.user = users(:floor) }
  end

  test "asks who unloaded it and whether it matches, and needs comments when it doesn't" do
    check = GoodsReceipt.new(purchase_order: purchase_orders(:albion_sent), received_on: Date.current)
    assert_not check.valid?
    assert_includes check.errors.full_messages, "Unloaded by is needed: who unloaded the delivery?"
    assert_includes check.errors.full_messages, "Delivery check needs an answer: does the delivery match the purchase order?"

    check.assign_attributes(unloaded_by: " Dave  Hirst ", matches_po: false)
    assert_not check.valid?
    assert_includes check.errors.full_messages, "Comments are needed to say what doesn't match"

    check.comments = "Two pallets short"
    assert check.valid?
    assert_equal "Dave Hirst", check.unloaded_by
  end

  test "goods in saves the check with the bags, and nothing without it" do
    receipt = receive({ unloaded_by: "Dave Hirst", matches_po: "true" })
    assert receipt.save, receipt.errors.full_messages.to_sentence
    check = receipt.goods_receipt
    assert check.persisted?
    assert_equal [ purchase_orders(:albion_sent), Date.current, users(:floor) ], [ check.purchase_order, check.received_on, check.user ]
    assert_equal receipt.lots.map(&:id).sort, check.lots.map(&:id).sort
    assert_equal [ 2, 1_100_000 ], [ check.units, check.total_g ]
    assert_not check.query?

    assert_no_difference -> { Lot.count } do
      receipt = receive({ matches_po: "false" })
      assert_not receipt.save
      assert_includes receipt.errors.full_messages, "Unloaded by is needed: who unloaded the delivery?"
      assert_includes receipt.errors.full_messages, "Comments are needed to say what doesn't match"
    end
  end

  test "a delivery that doesn't match emails whoever raised the PO, until the office clears it (Q114)" do
    purchase_orders(:albion_sent).update!(raised_by: users(:office))
    receipt = receive({ unloaded_by: "Dave Hirst", matches_po: "false", comments: "One pallet short" }, weights: [ "550" ])
    assert_enqueued_emails 1 do
      assert receipt.save
    end
    check = receipt.goods_receipt
    assert check.query?
    assert purchase_orders(:albion_sent).query?
    assert_includes PurchaseOrder.with_queries, purchase_orders(:albion_sent)
    assert_equal users(:office).email_address, check.query_recipient

    check.clear_query!(user: users(:office))
    assert_not check.query?
    assert_equal users(:office), check.query_cleared_by
    assert_not purchase_orders(:albion_sent).reload.query?
    assert_raises(ArgumentError) { check.clear_query!(user: users(:office)) }
  end

  test "with no one to tell, the query goes to the company's purchasing address" do
    check = GoodsReceipt.new(purchase_order: purchase_orders(:albion_sent))
    assert_equal "purchasing@example.com", check.query_recipient
    purchase_orders(:albion_sent).update!(raised_by: users(:deactivated))
    assert_equal "purchasing@example.com", check.query_recipient
  end

  test "units still to come on a line bought by the pallet" do
    line = purchase_order_lines(:albion_jade)
    assert_nil line.outstanding_units
    line.update_columns(pallets: 3, per_pallet_g: 1_100_000 / 3 + 1)
    assert_equal 3, line.reload.outstanding_units
    assert receive({ unloaded_by: "Dave Hirst", matches_po: "true" }, weights: [ "400" ]).save
    assert_equal 2, line.reload.outstanding_units
  end
end
