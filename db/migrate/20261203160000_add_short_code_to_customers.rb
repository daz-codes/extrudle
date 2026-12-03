# A short code per customer (LVF) that starts its specs' SKUs (LVF-700-250).
# Blank means it's guessed from the name (Customer#sku_prefix).
class AddShortCodeToCustomers < ActiveRecord::Migration[8.1]
  def change
    add_column :customers, :short_code, :string
  end
end
