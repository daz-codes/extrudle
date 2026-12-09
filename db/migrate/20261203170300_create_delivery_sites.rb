# Each customer has a list of delivery sites, and an order picks one of its
# customer's sites from a dropdown (3 Dec 2026). Sites typed on existing orders
# are added to their customer's list and the orders point at them.
class CreateDeliverySites < ActiveRecord::Migration[8.1]
  def up
    create_table :delivery_sites do |t|
      t.references :customer, null: false, foreign_key: true
      t.string :name, null: false
      t.text :address
      t.boolean :active, default: true, null: false
      t.timestamps
    end
    add_index :delivery_sites, [ :customer_id, :name ], unique: true
    add_reference :sales_orders, :delivery_site, foreign_key: true

    execute <<~SQL
      INSERT INTO delivery_sites (customer_id, name, active, created_at, updated_at)
      SELECT DISTINCT customer_id, delivery_site, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
      FROM sales_orders WHERE delivery_site IS NOT NULL AND delivery_site <> ''
    SQL
    execute <<~SQL
      UPDATE sales_orders SET delivery_site_id = (
        SELECT id FROM delivery_sites
        WHERE delivery_sites.customer_id = sales_orders.customer_id AND delivery_sites.name = sales_orders.delivery_site)
      WHERE delivery_site IS NOT NULL AND delivery_site <> ''
    SQL
    remove_column :sales_orders, :delivery_site
  end

  def down
    add_column :sales_orders, :delivery_site, :string
    execute "UPDATE sales_orders SET delivery_site = (SELECT name FROM delivery_sites WHERE delivery_sites.id = sales_orders.delivery_site_id)"
    remove_reference :sales_orders, :delivery_site, foreign_key: true
    drop_table :delivery_sites
  end
end
