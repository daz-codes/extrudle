# Slice 16c: the goods received check (the GRN tab of the production manager's
# PO template). One per delivery received through goods in; its bags point to it.
class CreateGoodsReceipts < ActiveRecord::Migration[8.1]
  def change
    create_table :goods_receipts do |t|
      t.references :purchase_order, null: false, foreign_key: true
      t.date :received_on, null: false
      t.string :unloaded_by, null: false
      t.boolean :matches_po, null: false
      t.text :comments
      t.references :user, foreign_key: true
      t.datetime :query_cleared_at
      t.references :query_cleared_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_reference :lots, :goods_receipt, foreign_key: true
  end
end
