require "test_helper"

class SupplierTest < ActiveSupport::TestCase
  test "known as is optional, and blank means the same as the name" do
    supplier = suppliers(:albion)
    supplier.update!(known_as: "  ")
    assert_nil supplier.known_as
    assert_equal "Albion Polymers", supplier.display_name
  end

  test "shows the name people use first, with the company name" do
    supplier = Supplier.create!(name: "Polymers Trading International AG", known_as: " Neopet ", currency: "EUR")
    assert_equal "Neopet", supplier.known_as
    assert_equal "Neopet · Polymers Trading International AG", supplier.display_name
    assert_equal supplier.display_name, supplier.to_s
  end

  test "sorts and searches by the name people use" do
    neopet = Supplier.create!(name: "Polymers Trading International AG", known_as: "Neopet")
    esterpet = Supplier.create!(name: "Biffa (EsterPET)", known_as: "Esterpet")
    names = Supplier.by_name.to_a
    assert_operator names.index(esterpet), :<, names.index(neopet)
    assert_operator names.index(suppliers(:albion)), :<, names.index(esterpet)
    assert_equal [ neopet ], Supplier.search("neo").to_a
  end

  test "POs go to one or two email addresses" do
    supplier = suppliers(:albion)
    supplier.update!(email: " Sales@Albion.example ", second_email: "")
    assert_equal [ "sales@albion.example" ], supplier.emails
    assert_nil supplier.second_email
    supplier.update!(second_email: "orders@albion.example")
    assert_equal [ "sales@albion.example", "orders@albion.example" ], supplier.emails
  end
end
