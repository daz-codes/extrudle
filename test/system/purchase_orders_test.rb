require "application_system_test_case"

class PurchaseOrdersTest < ApplicationSystemTestCase
  setup { sign_in users(:office) }

  test "confirm receipt of an uncertain email without sending another copy" do
    order = purchase_orders(:pacific_draft)
    order.email_attempts.create!(sender: users(:office), recipients: "orders@pacific.example", status: :uncertain)
    visit purchase_order_path(order)
    assert_text "Check email delivery"
    assert_no_button "Mark as sent"
    accept_confirm { click_on "Supplier received it" }
    assert_text "Email delivery recorded"
    assert_text "Emailed to orders@pacific.example"
    assert_button "Back to draft"
  end

  test "raise a PO, add lines, complete it and take it back to draft" do
    click_on "Purchasing"
    click_on "New purchase order"
    wait_for_turbo
    select "Pacific Resin Exports", from: "Supplier"
    fill_in "Expected delivery", with: (Date.current + 21)
    fill_in "Supplier ref", with: "PRE-Q-1"
    click_on "Create Purchase order"

    assert_text "PO-00004 was created"
    within("section", text: /incoterm/i) { assert_text "CIF" }

    select "JADE · CZ-302", from: "Material"
    fill_in "Total weight", with: "22,000" # kg, the only unit
    fill_in "Price per tonne", with: "1,240"
    assert_field "Delivery date", with: (Date.current + 21).iso8601
    fill_in "Comments", with: "Call before delivery"
    click_on "Add line"

    assert_text "Added JADE · CZ-302 to PO-00004"
    within("#lines-heading + table") { assert_text "$27,280.00"; assert_text "Call before delivery" }

    accept_confirm { click_on "Mark as completed" }
    assert_text "PO-00004 is completed"
    assert_text "Completed"
    assert_no_button "Add line"
    assert_link "Download PDF"

    accept_confirm { click_on "Back to draft" }
    assert_text "PO-00004 is back to draft"
    assert_button "Add line"
  end

  test "a line bought by the pallet works out its total weight (Slice 16a)" do
    visit purchase_order_path(purchase_orders(:pacific_draft))
    select "JADE · CZ-302", from: "Material"
    fill_in "Pallets", with: "4"
    fill_in "Weight per pallet", with: "1,100.5"
    assert_field "Total weight", with: "4,402", readonly: true
    fill_in "Price per tonne", with: "1,240"
    click_on "Add line"

    assert_text "Added JADE · CZ-302 to PO-00001"
    assert_text "4 × 1,100.5 kg"
    assert_text "4,402 kg"
  end
end
