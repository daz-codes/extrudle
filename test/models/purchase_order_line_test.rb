require "test_helper"

class PurchaseOrderLineTest < ActiveSupport::TestCase
  def line(**attrs)
    PurchaseOrderLine.new({ purchase_order: purchase_orders(:pacific_draft), material: materials(:jade), price_per_tonne: "1,240" }.merge(attrs))
  end

  test "quantity in kg is stored as grams; tonnes aren't a unit any more" do
    assert_equal 1_100_000, line(quantity: "1,100").quantity_g
    l = line(quantity: "22,500.5")
    assert_equal 22_500_500, l.quantity_g
    l.save!
    assert_equal [ "22500.5", "kg" ], [ PurchaseOrderLine.find(l.id).quantity.to_s, l.quantity_unit ]
    assert_not line(quantity: "22.5", quantity_unit: "t").valid?
  end

  test "quantity must be a positive number no finer than a gram" do
    assert_not line(quantity: "0").valid?
    assert line(quantity: "lots").tap(&:validate).errors.of_kind?(:quantity, :not_a_number)
    assert_not line(quantity: "1.0005").valid?
  end

  test "price per tonne is required and stored in mills (3 decimal places)" do
    assert_equal 1_240_000, line(quantity: "1").price_per_tonne_mills
    assert_not line(quantity: "1", price_per_tonne: "").valid?
    assert_not line(quantity: "1", price_per_tonne: "cheap").valid?
    assert line(quantity: "1", price_per_tonne: "1.234").valid?, "3 decimal places are fine"
    assert_not line(quantity: "1", price_per_tonne: "1.2345").valid?
  end

  test "total is quantity times price per tonne, rounded half up to the penny" do
    assert_equal 2_728_000, line(quantity: "22,000").total_cents # 22,000 kg × 1,240.00 per tonne
    assert_equal 1, line(quantity: "0.005", price_per_tonne: "1000").total_cents  # 0.5 p
    assert_equal 0, line(quantity: "0.004", price_per_tonne: "1000").total_cents  # 0.4 p
    assert_equal 2_716_047, line(quantity: "22,000", price_per_tonne: "1,234.567").total_cents # £27,160.474 rounds to £27,160.47
    assert_equal 1_364_00, line(quantity: "1100").total_cents
  end

  test "in-house and inactive materials can't be bought" do
    assert line(quantity: "1", material: materials(:regrind)).tap(&:validate).errors.include?(:material)
    materials(:jade).update!(active: false)
    assert_not line(quantity: "1").valid?
  end

  test "lines can only change on a draft" do
    l = purchase_order_lines(:albion_jade)
    l.quantity = "2000"
    assert_not l.valid?
    assert_match "Take it back to draft", l.errors[:base].first
  end

  test "currency comes from the PO" do
    assert_equal "USD", line.currency
  end

  test "bought by the pallet: pallets × weight per pallet is the quantity, whatever total was typed (Slice 16a)" do
    l = line(pallets: "4", per_pallet_kg: "1,100.5", quantity: "1")
    assert l.valid?
    assert_equal [ 4, 1_100_500, 4_402_000 ], [ l.pallets, l.per_pallet_g, l.quantity_g ]
    assert l.by_pallet?

    l = line(pallets: "4", per_pallet_kg: "1,100", quantity: "lots")
    assert l.valid?, "a bad total is ignored when the pallets give it"
    assert_equal 4_400_000, l.quantity_g
  end

  test "pallets and weight per pallet go together, as whole positive numbers" do
    assert line(quantity: "1,000").valid?, "by weight alone"
    assert line(pallets: "4", quantity: "1,000").tap(&:validate).errors.include?(:per_pallet_kg)
    assert line(per_pallet_kg: "1,100", quantity: "1,000").tap(&:validate).errors.include?(:pallets)
    assert line(pallets: "0", per_pallet_kg: "1,100").tap(&:validate).errors.include?(:pallets)
    assert line(pallets: "2.5", per_pallet_kg: "1,100").tap(&:validate).errors.include?(:pallets)
    assert line(pallets: "2", per_pallet_kg: "heavy").tap(&:validate).errors.include?(:per_pallet_kg)
  end
end
