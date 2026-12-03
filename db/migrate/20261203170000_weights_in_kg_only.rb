# Everything is entered and shown in kg now (3 Dec 2026). quantity_g is
# unchanged; only the unit the line reopens in moves from tonnes to kg.
class WeightsInKgOnly < ActiveRecord::Migration[8.1]
  def up
    execute "UPDATE sales_order_lines SET quantity_unit = 'kg' WHERE quantity_unit = 't'"
    execute "UPDATE purchase_order_lines SET quantity_unit = 'kg' WHERE quantity_unit = 't'"
  end

  def down
  end
end
