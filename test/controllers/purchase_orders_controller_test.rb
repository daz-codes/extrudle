require "test_helper"

class PurchaseOrdersControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:office) }

  test "floor users are kept out" do
    sign_out
    sign_in_as users(:floor)
    get purchase_orders_path
    assert_redirected_to floor_root_path
  end

  test "index shows open POs by expected date and flags overdue ones" do
    get purchase_orders_path
    assert_response :success
    assert_select "a", text: "PO-00001"
    assert_select "a", text: "PO-00003", count: 0
    assert_select "tr#purchase_order_#{purchase_orders(:albion_sent).id}", /overdue/
  end

  test "index filters by status, supplier and search" do
    get purchase_orders_path(status: "received")
    assert_select "a", text: "PO-00003"
    assert_select "tbody tr", 1

    get purchase_orders_path(supplier: suppliers(:pacific).id)
    assert_select "a", text: "PO-00001"
    assert_select "a", text: "PO-00002", count: 0

    get purchase_orders_path(q: "oc-1182")
    assert_select "a", text: "PO-00002"
    assert_select "a", text: "PO-00001", count: 0
  end

  test "a new PO can be in another currency from its supplier's" do
    get new_purchase_order_path
    assert_select "select[name='purchase_order[currency]'] option[selected]", count: 0
    assert_select "select[name='purchase_order[currency]'] option", text: "Same as the supplier"

    post purchase_orders_path, params: { purchase_order: { supplier_id: suppliers(:pacific).id, expected_on: Date.current + 20, currency: "GBP" } }
    assert_equal "GBP", PurchaseOrder.order(:id).last.currency

    post purchase_orders_path, params: { purchase_order: { supplier_id: "", expected_on: Date.current + 20, currency: "EUR" } }
    assert_response :unprocessable_content
    assert_select "select[name='purchase_order[currency]'] option[selected]", text: "EUR"
  end

  test "create a PO, then add a line in kg" do
    assert_difference "PurchaseOrder.count" do
      post purchase_orders_path, params: { purchase_order: { supplier_id: suppliers(:pacific).id, expected_on: Date.current + 20, supplier_ref: " q-9 " } }
    end
    order = PurchaseOrder.order(:id).last
    assert_redirected_to purchase_order_path(order)
    assert_equal [ "PO-00004", "USD", "CIF", "q-9" ], [ order.number, order.currency, order.incoterm, order.supplier_ref ]

    post purchase_order_lines_path(order), params: { purchase_order_line: {
      material_id: materials(:jade).id, quantity: "44,000", price_per_tonne: "1,240.50" } }
    assert_redirected_to purchase_order_path(order)
    line = order.lines.sole
    assert_equal [ 44_000_000, 1_240_500 ], [ line.quantity_g, line.price_per_tonne_mills ]

    get purchase_order_path(order)
    assert_select "td", text: "$54,582.00"
  end

  test "an invalid line re-renders the PO with errors" do
    order = purchase_orders(:pacific_draft)
    post purchase_order_lines_path(order), params: { purchase_order_line: { material_id: materials(:jade).id, quantity: "lots", price_per_tonne: "" } }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Quantity is not a number/
    assert_equal 1, order.lines.count
  end

  test "currency and supplier can't change once there are lines" do
    order = purchase_orders(:pacific_draft)
    patch purchase_order_path(order), params: { purchase_order: { currency: "GBP", supplier_id: suppliers(:albion).id, incoterm: "fob" } }
    assert_redirected_to purchase_order_path(order)
    order.reload
    assert_equal [ "USD", suppliers(:pacific), "FOB" ], [ order.currency, order.supplier, order.incoterm ]
  end

  test "sent POs can't be edited until they go back to draft" do
    order = purchase_orders(:albion_sent)
    get edit_purchase_order_path(order)
    assert_redirected_to purchase_order_path(order)

    patch purchase_order_line_path(order, purchase_order_lines(:albion_jade)), params: { purchase_order_line: { quantity: "1" } }
    assert_redirected_to purchase_order_path(order)
    assert_equal 1_100_000, purchase_order_lines(:albion_jade).reload.quantity_g

    patch back_to_draft_purchase_order_path(order)
    assert order.reload.draft?
    patch purchase_order_line_path(order, purchase_order_lines(:albion_jade)), params: { purchase_order_line: { quantity: "1" } }
    assert_equal 1_000, purchase_order_lines(:albion_jade).reload.quantity_g
  end

  test "mark sent, cancel and reopen" do
    order = purchase_orders(:pacific_draft)
    patch mark_sent_purchase_order_path(order)
    assert_redirected_to purchase_order_path(order)
    assert order.reload.sent?

    patch mark_sent_purchase_order_path(order)
    assert_equal "Only draft purchase orders can be sent", flash[:alert]

    patch cancel_purchase_order_path(order)
    assert order.reload.cancelled?
    patch reopen_purchase_order_path(order)
    assert order.reload.draft?
  end

  test "remove a line from a draft" do
    order = purchase_orders(:pacific_draft)
    assert_difference "order.lines.count", -1 do
      delete purchase_order_line_path(order, purchase_order_lines(:pacific_jade))
    end
  end

  test "the PDF downloads, marked as a draft until sent" do
    get purchase_order_path(purchase_orders(:pacific_draft), format: :pdf)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match "PO-00001-draft.pdf", response.headers["Content-Disposition"]
    assert response.body.start_with?("%PDF")

    get purchase_order_path(purchase_orders(:albion_sent), format: :pdf)
    assert_match "PO-00002.pdf", response.headers["Content-Disposition"]
  end

  test "a new PO records who raised it, and takes delivery place and payment terms (Slice 16a)" do
    suppliers(:pacific).update!(payment_terms: "60 days")
    post purchase_orders_path, params: { purchase_order: { supplier_id: suppliers(:pacific).id, expected_on: Date.current + 20, deliver_to: "store" } }
    order = PurchaseOrder.order(:id).last
    assert_equal [ users(:office), "store", "60 days" ], [ order.raised_by, order.deliver_to, order.payment_terms ]

    patch purchase_order_path(order), params: { purchase_order: { payment_terms: "Cash with order", deliver_to: "site" } }
    assert_equal [ "Cash with order", "site" ], [ order.reload.payment_terms, order.deliver_to ]

    get purchase_order_path(order)
    assert_select "section", text: /Payment terms\s+Cash with order/
    assert_select "p", text: /Raised by #{users(:office).name}/
  end

  test "add a line by the pallet, then copy it (Slice 16a)" do
    order = purchase_orders(:pacific_draft)
    post purchase_order_lines_path(order), params: { purchase_order_line: {
      material_id: materials(:jade).id, pallets: "20", per_pallet_kg: "1,100", quantity: "", price_per_tonne: "1,240" } }
    line = order.lines.order(:id).last
    assert_equal [ 20, 1_100_000, 22_000_000 ], [ line.pallets, line.per_pallet_g, line.quantity_g ]

    get purchase_order_path(order)
    assert_select "#purchase_order_line_#{line.id} td", text: "20 × 1,100 kg"
    assert_select "a[href=?]", purchase_order_path(order, copy: line.id, anchor: "add-line-heading"), text: "Copy"

    get purchase_order_path(order, copy: line.id)
    assert_select "h2#add-line-heading", text: "Add a copy of the line"
    assert_select "input[name='purchase_order_line[pallets]'][value='20']"
    assert_select "input[name='purchase_order_line[per_pallet_kg]'][value='1100']"
    assert_select "select[name='purchase_order_line[material_id]'] option[selected][value='#{materials(:jade).id}']"
  end

  test "email a draft to the supplier from its page (Slice 16b)" do
    order = purchase_orders(:pacific_draft)
    get purchase_order_path(order)
    assert_select "button", text: "Email to supplier", count: 0 # no email address yet
    assert_select "p", /add an email address to Pacific Resin Exports/

    suppliers(:pacific).update!(email: "sales@pacific.example", second_email: "orders@pacific.example")
    get purchase_order_path(order)
    assert_select "form[action=?] button", email_purchase_order_path(order), text: "Email to supplier"

    assert_emails 1 do
      post email_purchase_order_path(order)
    end
    assert_redirected_to purchase_order_path(order)
    assert_equal "PO-00001 was emailed to sales@pacific.example and orders@pacific.example, with a copy to you. It's marked as sent.", flash[:notice]
    assert order.reload.sent?

    follow_redirect!
    assert_select "p", /Emailed to sales@pacific.example, orders@pacific.example on .* by #{users(:office).name}/
    assert_select "form[action=?] button", email_purchase_order_path(order), text: "Email again"
  end

  test "replaying a send form cannot duplicate an email, but a fresh resend can" do
    order = purchase_orders(:pacific_draft)
    suppliers(:pacific).update!(email: "orders@pacific.example")
    assert_emails 1 do
      2.times { post email_purchase_order_path(order), params: { previous_attempt: "0" } }
    end
    assert_match "Another email", flash[:alert]
    assert_emails 1 do
      post email_purchase_order_path(order), params: { previous_attempt: order.email_attempts.sole.id }
    end
  end

  test "an uncertain send blocks draft changes and can be confirmed without resending" do
    order = purchase_orders(:pacific_draft)
    attempt = order.email_attempts.create!(sender: users(:admin), recipients: "orders@pacific.example", status: :uncertain)
    get purchase_order_path(order)
    assert_select "h2", "Check email delivery"
    assert_select "button", text: "Mark as sent", count: 0
    assert_select "button", text: "Add line", count: 0
    patch cancel_purchase_order_path(order)
    assert_match "Check email delivery", flash[:alert]
    assert_no_difference "PurchaseOrderLine.count" do
      delete purchase_order_line_path(order, order.lines.first)
    end
    assert_no_emails do
      patch resolve_email_purchase_order_path(order), params: { attempt_id: attempt.id, outcome: "sent" }
    end
    assert_redirected_to purchase_order_path(order)
    assert order.reload.sent?
    assert_equal users(:office), attempt.reload.resolved_by
    assert_equal users(:admin), order.emailed_by
  end

  test "a PO that can't be emailed says why" do
    post email_purchase_order_path(purchase_orders(:pacific_draft))
    assert_redirected_to purchase_order_path(purchase_orders(:pacific_draft))
    assert_match "has no email address", flash[:alert]
  end
end
