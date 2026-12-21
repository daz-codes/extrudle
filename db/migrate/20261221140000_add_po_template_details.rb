# Slice 16a: what the production manager's PO template asks for. A second email
# and usual payment terms per supplier; payment terms, where it's delivered and
# who raised it per PO; and lines bought as pallets × kg per pallet.
class AddPoTemplateDetails < ActiveRecord::Migration[8.1]
  def change
    add_column :suppliers, :second_email, :string
    add_column :suppliers, :payment_terms, :string

    add_column :purchase_orders, :payment_terms, :string
    add_column :purchase_orders, :deliver_to, :string, null: false, default: "site"
    add_reference :purchase_orders, :raised_by, foreign_key: { to_table: :users }

    add_column :purchase_order_lines, :pallets, :integer
    add_column :purchase_order_lines, :per_pallet_g, :integer
    add_check_constraint :purchase_order_lines, "pallets IS NULL OR pallets > 0", name: "purchase_order_lines_pallets_positive"
    add_check_constraint :purchase_order_lines, "per_pallet_g IS NULL OR per_pallet_g > 0", name: "purchase_order_lines_per_pallet_positive"
  end
end
