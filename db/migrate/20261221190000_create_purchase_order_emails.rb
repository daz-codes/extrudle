class CreatePurchaseOrderEmails < ActiveRecord::Migration[8.1]
  def change
    create_table :purchase_order_emails do |t|
      t.references :purchase_order, null: false, foreign_key: true
      t.references :sender, null: false, foreign_key: { to_table: :users }
      t.references :resolved_by, foreign_key: { to_table: :users }
      t.string :recipients, null: false
      t.string :status, null: false, default: "pending"
      t.timestamps
    end

    add_index :purchase_order_emails, :purchase_order_id, unique: true,
      where: "status IN ('pending', 'uncertain')", name: "one_unresolved_email_per_purchase_order"
  end
end
