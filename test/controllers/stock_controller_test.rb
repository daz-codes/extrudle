require "test_helper"

class StockControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:office) }

  test "floor users are kept out" do
    sign_out
    sign_in_as users(:floor)
    [ stock_path, lots_path, lot_path(lots(:jade_opening)), new_lot_path, purchase_order_path(purchase_orders(:albion_sent)) ].each do |path|
      get path
      assert_redirected_to floor_root_path
    end
  end

  test "stock on hand by category, material and location" do
    get stock_path
    assert_response :success
    assert_select "tr#stock_material_#{materials(:jade).id}", /1,000 kg/
    assert_select "tr#stock_material_#{materials(:jade).id}", /1,100 kg/ # on order
    assert_select "tr#stock_material_#{materials(:regrind).id}", /500 kg/
  end

  test "goods in starts in storage for a PO delivered to the off-site store (Slice 16a)" do
    order = purchase_orders(:albion_sent)
    order.update_columns(deliver_to: "store")
    get new_purchase_order_receipt_path(order)
    assert_select "input[name='receipt[location]'][value=storage][checked]"
  end

  test "receive goods against a PO, then land on its lots ready to label" do
    order = purchase_orders(:albion_sent)
    line = purchase_order_lines(:albion_jade)
    get new_purchase_order_receipt_path(order)
    assert_response :success

    assert_difference -> { Lot.count } => 2, -> { StockMovement.count } => 2 do
      post purchase_order_receipts_path(order), params: { receipt: {
        purchase_order_line_id: line.id, quantity_unit: "kg", quantity: "1,100", bags: "2", first_bag_no: "939",
        supplier_lot_ref: "CZ-9", delivery_ref: "DN-1", received_on: Date.current, location: "on_site", goods_receipt: { unloaded_by: "Dave Hirst", matches_po: "true" } } }
    end
    assert_redirected_to lots_path(po_line: line.id, received_on: Date.current)
    assert_equal "Received 2 bags of JADE as L-2026-000004 to L-2026-000005. Print their labels below.", flash[:notice]
    assert order.reload.received?
    assert_equal users(:office), StockMovement.last.user

    follow_redirect!
    assert_select "a", text: "Print 4 labels" # two per bag (Q118)
  end

  test "invalid goods in re-renders with errors" do
    order = purchase_orders(:albion_sent)
    post purchase_order_receipts_path(order), params: { receipt: { purchase_order_line_id: purchase_order_lines(:albion_jade).id, quantity: "", bags: "0" } }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Quantity/
  end

  test "goods in with each bag weighed (Q26)" do
    order = purchase_orders(:albion_sent)
    post purchase_order_receipts_path(order), params: { receipt: { purchase_order_line_id: purchase_order_lines(:albion_jade).id, bag_weights: [ "" ] } }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Enter the weight of each bag/

    assert_difference -> { Lot.count } => 2 do
      post purchase_order_receipts_path(order), params: { receipt: {
        purchase_order_line_id: purchase_order_lines(:albion_jade).id, bag_weights: [ "612.5", "487.5", "" ],
        received_on: Date.current, location: "on_site", goods_receipt: { unloaded_by: "Dave Hirst", matches_po: "true" } } }
    end
    assert_equal [ 612_500, 487_500 ], Lot.order(:id).last(2).map(&:initial_g)
    assert order.reload.received?
  end

  test "a large delivery asks for confirmation, then goes through" do
    order = purchase_orders(:albion_sent)
    params = { purchase_order_line_id: purchase_order_lines(:albion_jade).id, quantity: "22,000", bags: "2",
               received_on: Date.current, location: "on_site", goods_receipt: { unloaded_by: "Dave Hirst", matches_po: "true" } }
    assert_no_difference -> { Lot.count } do
      post purchase_order_receipts_path(order), params: { receipt: params }
    end
    assert_response :unprocessable_content
    assert_select "input[type=checkbox][name='receipt[confirm_large_delivery]']"

    assert_difference -> { Lot.count } => 2 do
      post purchase_order_receipts_path(order), params: { receipt: params.merge(confirm_large_delivery: "1") }
    end
  end

  test "drafts can't be received against" do
    order = purchase_orders(:pacific_draft)
    get new_purchase_order_receipt_path(order)
    assert_redirected_to purchase_order_path(order)
  end

  test "close a part-received PO short" do
    order = purchase_orders(:albion_sent)
    Stock::Receipt.new(purchase_order_line: purchase_order_lines(:albion_jade), quantity: "500").save!
    patch close_short_purchase_order_path(order)
    assert_redirected_to purchase_order_path(order)
    assert order.reload.received?
    follow_redirect!
    assert_select "p", /Closed short/
  end

  test "add stock without a PO" do
    assert_difference "Lot.count", 4 do
      post lots_path, params: { receipt: { material_id: materials(:regrind).id, quantity: "2,960", bags: "4", received_on: Date.current, location: "on_site" } }
    end
    assert_equal [ 740_000 ], Lot.last(4).map(&:initial_g).uniq
  end

  test "lot list filters, hides used-up lots unless asked" do
    get lots_path
    assert_select "a", text: "L-2026-000001"
    assert_select "a", text: "L-2026-000003", count: 0

    get lots_path(empty: "1")
    assert_select "a", text: "L-2026-000003"

    get lots_path(location: "storage")
    assert_select "tbody tr", 1
    assert_select "a", text: "L-2026-000002"

    get lots_path(q: "cz302-26")
    assert_select "a", text: "L-2026-000001"
    assert_select "a", text: "L-2026-000002", count: 0
  end

  test "lot page shows its history; moving and adjusting post movements" do
    lot = lots(:jade_opening)
    get lot_path(lot)
    assert_response :success
    assert_select "td", /Received into on site/

    patch move_lot_path(lot), params: { location: "in_transit" }
    assert_redirected_to lot_path(lot)
    assert lot.reload.in_transit?

    post lot_adjustment_path(lot), params: { stock_adjustment: { counted_kg: "990", reason: "Reweighed" } }
    assert_redirected_to lot_path(lot)
    assert_equal 990_000, lot.quantity_g

    post lot_adjustment_path(lot), params: { stock_adjustment: { counted_kg: "990", reason: "" } }
    assert_response :unprocessable_content
  end

  test "a stale recount shows the new balance and requires confirmation" do
    lot = lots(:jade_opening)
    get new_lot_adjustment_path(lot)
    assert_select "input[name='stock_adjustment[expected_g]'][value='1000000']"
    Stock::Adjustment.new(lot:, counted_kg: "990", reason: "Reweighed").save!

    assert_no_difference "StockMovement.count" do
      post lot_adjustment_path(lot), params: { stock_adjustment: { expected_g: "1000000", counted_kg: "980", reason: "Count" } }
    end
    assert_response :unprocessable_content
    assert_match "The weight changed", response.body
    assert_select "input[name='stock_adjustment[expected_g]'][value='990000']"
  end

  test "label sheet has two QR labels per lot (Q118)" do
    get labels_lots_path
    assert_response :success
    assert_select "article.lot-label", 4
    assert_select "article[data-lot='#{lots(:jade_opening).id}']", 2
    assert_select "article[data-lot='#{lots(:jade_opening).id}'] svg", 2
    assert_select "article[data-lot='#{lots(:jade_opening).id}']", /CZ302-26-001/
    assert_select ".print-toolbar", /4 labels.*for 2 bags/m

    get labels_lots_path(ids: [ lots(:jade_used_up).id ])
    assert_select "article.lot-label", 2
  end

  test "label sheet can print one copy and start part way down a used sheet (Slice 16d)" do
    lot = lots(:jade_opening)
    get labels_lots_path(ids: [ lot.id ], copies: 1, skip: 5)
    assert_select ".lot-sheet > *", 6
    assert_select ".lot-sheet > .lot-label-skipped", 5
    assert_select ".lot-sheet > :last-child[data-lot='#{lot.id}']"
    assert_select "select#copies option[selected]", text: "1"
    assert_select "select#skip option[selected]", text: "6"
    assert_select "form input[type=hidden][name='ids[]'][value='#{lot.id}']"

    get labels_lots_path(ids: [ lot.id ], copies: 99, skip: 99)
    assert_select ".lot-sheet", 2 # 7 skipped, then 8 copies
    assert_select "article.lot-label", 8
  end

  test "a delivery that doesn't match needs comments, then shows as a query until it's cleared (Slice 16c)" do
    order = purchase_orders(:albion_sent)
    order.update!(raised_by: users(:admin))
    params = { purchase_order_line_id: purchase_order_lines(:albion_jade).id, bag_weights: [ "550" ], received_on: Date.current,
               location: "on_site", goods_receipt: { unloaded_by: "Dave Hirst", matches_po: "false" } }

    get new_purchase_order_receipt_path(order)
    assert_select "[data-controller=receipt-check]"
    assert_select "select[name='receipt[goods_receipt][unloaded_by]'] option", text: "Dave Hirst"
    assert_select "input[type=radio][name='receipt[goods_receipt][matches_po]']", count: 2

    assert_no_difference -> { Lot.count } do
      post purchase_order_receipts_path(order), params: { receipt: params }
    end
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Comments are needed to say what doesn't match/

    assert_enqueued_emails 1 do
      post purchase_order_receipts_path(order), params: { receipt: params.deep_merge(goods_receipt: { comments: "One pallet short" }) }
    end
    assert_match "#{users(:admin).name} has been told it doesn't match.", flash[:notice]

    get purchase_orders_path
    assert_select "#purchase_order_#{order.id} .badge", text: "Query"
    get purchase_order_path(order)
    assert_select "section[aria-labelledby=deliveries-heading] tr", /Dave Hirst.*JADE.*550 kg.*Query.*One pallet short/m

    receipt = order.goods_receipts.sole
    delete goods_receipt_query_path(receipt)
    assert_redirected_to purchase_order_path(order)
    assert_not receipt.reload.query?
    follow_redirect!
    assert_select "section[aria-labelledby=deliveries-heading]", /Cleared .* by #{users(:office).name}/
  end
end
