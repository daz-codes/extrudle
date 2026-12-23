# Each PO line has its own delivery date and comments (Daz, 23 Dec 2026).
# Existing lines take their PO's expected delivery date. Additive only.
class AddDeliveryDateAndNotesToPurchaseOrderLines < ActiveRecord::Migration[8.1]
  def up
    add_column :purchase_order_lines, :expected_on, :date
    add_column :purchase_order_lines, :notes, :text
    execute <<~SQL
      UPDATE purchase_order_lines
      SET expected_on = (SELECT expected_on FROM purchase_orders WHERE purchase_orders.id = purchase_order_lines.purchase_order_id)
    SQL
  end

  def down
    remove_column :purchase_order_lines, :notes
    remove_column :purchase_order_lines, :expected_on
  end
end
