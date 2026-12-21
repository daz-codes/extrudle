class AddKnownAsToSuppliers < ActiveRecord::Migration[8.1]
  def change
    add_column :suppliers, :known_as, :string
  end
end
