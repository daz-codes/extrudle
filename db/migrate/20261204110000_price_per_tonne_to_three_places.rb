# Prices per tonne go to 3 decimal places (Daz, 4 Dec 2026), e.g. £1,234.567/t.
# They're stored in thousandths of the currency unit (mills: 1p = 10 mills)
# instead of pence, so existing prices are multiplied by 10 and don't change.
# Line totals are still rounded to the penny.
class PricePerTonneToThreePlaces < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint :purchase_order_lines, name: "purchase_order_lines_price_non_negative"
    rename_column :purchase_order_lines, :price_per_tonne_cents, :price_per_tonne_mills
    execute "UPDATE purchase_order_lines SET price_per_tonne_mills = price_per_tonne_mills * 10"
    add_check_constraint :purchase_order_lines, "price_per_tonne_mills >= 0", name: "purchase_order_lines_price_non_negative"

    remove_check_constraint :sales_order_lines, name: "sales_order_lines_price_non_negative"
    rename_column :sales_order_lines, :price_per_tonne_cents, :price_per_tonne_mills
    execute "UPDATE sales_order_lines SET price_per_tonne_mills = price_per_tonne_mills * 10 WHERE price_per_tonne_mills IS NOT NULL"
    add_check_constraint :sales_order_lines, "price_per_tonne_mills IS NULL OR price_per_tonne_mills >= 0", name: "sales_order_lines_price_non_negative"
  end

  def down
    remove_check_constraint :purchase_order_lines, name: "purchase_order_lines_price_non_negative"
    execute "UPDATE purchase_order_lines SET price_per_tonne_mills = (price_per_tonne_mills + 5) / 10"
    rename_column :purchase_order_lines, :price_per_tonne_mills, :price_per_tonne_cents
    add_check_constraint :purchase_order_lines, "price_per_tonne_cents >= 0", name: "purchase_order_lines_price_non_negative"

    remove_check_constraint :sales_order_lines, name: "sales_order_lines_price_non_negative"
    execute "UPDATE sales_order_lines SET price_per_tonne_mills = (price_per_tonne_mills + 5) / 10 WHERE price_per_tonne_mills IS NOT NULL"
    rename_column :sales_order_lines, :price_per_tonne_mills, :price_per_tonne_cents
    add_check_constraint :sales_order_lines, "price_per_tonne_cents IS NULL OR price_per_tonne_cents >= 0", name: "sales_order_lines_price_non_negative"
  end
end
