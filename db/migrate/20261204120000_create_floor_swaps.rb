# The floor reordering jobs in the next few days (Daz, 4 Dec 2026, for the production manager):
# every swap is kept, with who did it and any job it made late, so the office
# can see what changed.
class CreateFloorSwaps < ActiveRecord::Migration[8.1]
  def change
    create_table :floor_swaps do |t|
      t.references :line, null: false, foreign_key: true
      t.references :schedule_block, foreign_key: { on_delete: :nullify }
      t.references :user, foreign_key: true
      t.string :direction, null: false
      t.string :summary, null: false
      t.text :made_late
      t.datetime :created_at, null: false
    end
  end
end
