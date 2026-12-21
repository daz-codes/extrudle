require "test_helper"

class GoodsReceiptMailerTest < ActionMailer::TestCase
  test "tells whoever raised the PO what came in and what doesn't match (Slice 16c)" do
    travel_to Time.zone.parse("2026-11-25 10:00") do
      order = purchase_orders(:albion_sent)
      order.update!(raised_by: users(:office))
      receipt = Stock::Receipt.new(purchase_order_line: purchase_order_lines(:albion_jade), bag_weights: [ "550" ],
        goods_receipt: GoodsReceipt.new(unloaded_by: "Dave Hirst", matches_po: false, comments: "One pallet short"))
      assert receipt.save

      mail = GoodsReceiptMailer.with(goods_receipt: receipt.goods_receipt).query
      assert_equal [ users(:office).email_address ], mail.to
      assert_equal "Delivery query: PO-00002 from Albion Polymers", mail.subject
      body = mail.body.to_s
      assert_includes body, "unloaded by Dave Hirst"
      assert_includes body, "JADE · CZ-302: 1 unit, 550 kg"
      assert_includes body, "1,100 kg ordered, 550 kg received so far"
      assert_includes body, "One pallet short"
      assert_includes body, "/purchasing/#{order.id}"
    end
  end
end
