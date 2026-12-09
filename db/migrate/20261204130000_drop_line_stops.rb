# "Extruder stopped" is replaced by "Pause job" on a running log (Daz, 4 Dec 2026).
class DropLineStops < ActiveRecord::Migration[8.1]
  def up
    drop_table :line_stops
  end

  def down
    create_table :line_stops do |t|
      t.references :line, null: false, foreign_key: true
      t.datetime :stopped_at, null: false
      t.datetime :restarted_at
      t.text :reason
      t.references :stopped_by, foreign_key: { to_table: :users }
      t.references :restarted_by, foreign_key: { to_table: :users }
      t.references :schedule_block, foreign_key: { on_delete: :nullify }
      t.timestamps
    end
  end
end
