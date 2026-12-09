# A supplier's Sage purchase ledger account ("PL Code", e.g. S.X001), from
# the production manager's raw material supplier list (Daz, 9 Dec 2026), like customers have.
class AddSageAccountRefToSuppliers < ActiveRecord::Migration[8.1]
  def change
    add_column :suppliers, :sage_account_ref, :string
  end
end
