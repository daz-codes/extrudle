require "application_system_test_case"

# Goods in on the floor (Slice 12).
class FloorGoodsInTest < ApplicationSystemTestCase
  test "an operator receives a delivery and gets its labels" do
    sign_in users(:floor)
    click_on "Goods in"
    click_on "Albion" # PO-00002
    click_on "Receive goods"
    wait_for_turbo

    codes = Lot.next_codes(2) # lot codes carry the year
    fill_in "Bag 1", with: "600"
    find_field("Bag 1").send_keys(:enter) # the next bag, as at the scale
    fill_in "Bag 2", with: "500"
    assert_text "2 bags, 1,100 kg in all"
    fill_in "First bag no.", with: "939"
    fill_in "Supplier batch no.", with: "CZ-77"
    assert_text "Still due: 1,100 kg. Entered: 2 units, 1,100 kg. Same as the PO."
    select "Dave Hirst", from: "Unloaded by"
    choose "Yes, it matches"
    click_on "Receive goods"

    assert_text "Received 2 bags of JADE as #{codes.first} to #{codes.last}. Print their labels below."
    within "section[aria-labelledby=received_today]" do
      assert_text "Bag 940"
      assert_link "Print labels"
    end
    assert_text "1,100 kg of 1,100 kg in"

    click_on "Reprint a label"
    fill_in "Lot code", with: codes.last.downcase
    click_on "Find bag"
    assert_text "Bag\n940"
    assert_link "Print 1 label"
    assert_link "Print 2 labels"
  end
end
