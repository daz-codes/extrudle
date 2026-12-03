# Staff who don't sign in: just a name and initials, so log forms can pick
# the technician or the initials from a list (3 Dec 2026).
class CreateStaffMembers < ActiveRecord::Migration[8.1]
  def change
    create_table :staff_members do |t|
      t.string :name, null: false
      t.string :initials, null: false
      t.boolean :active, default: true, null: false
      t.timestamps
    end
    add_index :staff_members, :initials, unique: true
  end
end
