require "test_helper"

class DeliverySitesControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:office) }

  test "add, rename and deactivate a customer's delivery site" do
    customer = customers(:rhine)
    post customer_delivery_sites_path(customer), params: { delivery_site: { name: "Eastfield", address: "Forest Vale\nGL14 2PH" } }
    assert_redirected_to customer_path(customer, anchor: "delivery_sites")
    site = customer.delivery_sites.sole
    follow_redirect!
    assert_select "#delivery_sites p", "Eastfield"

    patch customer_delivery_site_path(customer, site), params: { delivery_site: { name: "Eastfield East", active: "0" } }
    assert_equal [ "Eastfield East", false ], [ site.reload.name, site.active? ]

    post customer_delivery_sites_path(customer), params: { delivery_site: { name: "Eastfield East" } }
    assert_response :unprocessable_content
  end

  test "the order form offers the customer's active sites" do
    order = sales_orders(:bf_open)
    mine = order.customer.delivery_sites.create!(name: "Eastfield")
    order.customer.delivery_sites.create!(name: "Closed", active: false)
    other = customers(:rhine).delivery_sites.create!(name: "Elsewhere")

    get edit_sales_order_path(order)
    assert_select "select[name='sales_order[delivery_site_id]'] option[value='#{mine.id}']", "Eastfield"
    assert_select "select[name='sales_order[delivery_site_id]'] option", text: "Closed", count: 0
    assert_select "select[name='sales_order[delivery_site_id]'] option[value='#{other.id}']", 0

    get new_sales_order_path
    assert_select "select[name='sales_order[delivery_site_id]'] option[value='#{other.id}'][data-customer-id='#{other.customer_id}']"
  end
end
