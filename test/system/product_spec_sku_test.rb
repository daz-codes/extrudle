require "application_system_test_case"

# The SKU fills itself in on the spec form until someone types their own.
class ProductSpecSkuTest < ApplicationSystemTestCase
  setup do
    customers(:brightform).update!(short_code: "BF")
    sign_in users(:office)
  end

  test "the SKU follows the customer, width and thickness until typed over" do
    visit new_product_spec_path
    select "Brightform Packaging Ltd", from: "Customer"
    fill_in "Thickness", with: "300"
    fill_in "Width", with: "650"
    assert_field "SKU", with: "BF-650-300"

    fill_in "Width", with: "700"
    fill_in "Thickness", with: "250"
    assert_field "SKU", with: "BF-700-250-2" # BF-700-250 is taken

    fill_in "SKU", with: "BF-SPECIAL"
    fill_in "Width", with: "720"
    sleep 0.5 # past the form's 250 ms wait, so a fill would have happened
    assert_field "SKU", with: "BF-SPECIAL"

    click_on "Make SKU from the details"
    assert_field "SKU", with: "BF-720-250"

    fill_in "Max diameter", with: "1000"
    click_on "Create Product spec"
    assert_text "Spec BF-720-250 was added."
  end

  test "a stock spec starts STK" do
    visit new_product_spec_path
    fill_in "Thickness", with: "500"
    fill_in "Width", with: "900"
    assert_field "SKU", with: "STK-900-500"
  end
end
