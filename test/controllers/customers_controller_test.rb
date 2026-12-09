require "test_helper"

class CustomersControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:office) }

  test "show lists the customer's specs" do
    get customer_path(customers(:brightform))
    assert_response :success
    assert_select "a", text: "BF-700-250"
  end

  test "create" do
    assert_difference "Customer.count" do
      post customers_path, params: { customer: { name: "Westward Trays", currency: "GBP", active: "1" } }
    end
    assert_redirected_to customer_path(Customer.find_by!(name: "Westward Trays"))
  end

  test "create with errors re-renders" do
    post customers_path, params: { customer: { name: "", currency: "GBP" } }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Name can't be blank/
  end

  test "update and deactivate" do
    patch customer_path(customers(:rhine)), params: { customer: { active: "0" } }
    assert_redirected_to customer_path(customers(:rhine))
    assert_not customers(:rhine).reload.active?
  end

  test "customers have no planner colour to pick, but the saved one is kept" do
    customers(:rhine).update!(colour: "blackcurrant")
    get edit_customer_path(customers(:rhine))
    assert_select "input[name='customer[colour]']", 0

    patch customer_path(customers(:rhine)), params: { customer: { colour: "mango", notes: "Kept" } }
    assert_equal "blackcurrant", customers(:rhine).reload.colour
  end

  test "saves a short code for SKUs" do
    patch customer_path(customers(:rhine)), params: { customer: { short_code: "rv" } }
    assert_redirected_to customer_path(customers(:rhine))
    assert_equal "RV", customers(:rhine).reload.short_code

    get edit_customer_path(customers(:rhine))
    assert_select "input[name='customer[short_code]'][value=RV]"
  end
end
