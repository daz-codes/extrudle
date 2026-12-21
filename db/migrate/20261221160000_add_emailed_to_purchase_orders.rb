# Slice 16b: when a PO was emailed to the supplier, to which addresses and by whom.
class AddEmailedToPurchaseOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :purchase_orders, :emailed_at, :datetime
    add_column :purchase_orders, :emailed_to, :string
    add_reference :purchase_orders, :emailed_by, foreign_key: { to_table: :users }
  end
end
