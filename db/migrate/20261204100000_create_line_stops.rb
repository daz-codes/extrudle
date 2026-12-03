# An extruder stopping unexpectedly (Daz, 4 Dec 2026). The floor records when it
# stopped and when it ran again; on restart an unplanned maintenance block of
# that length goes on the plan and everything after it moves later.
class CreateLineStops < ActiveRecord::Migration[8.1]
  def change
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
    # One open stop per line.
    add_index :line_stops, :line_id, unique: true, where: "restarted_at IS NULL", name: "index_line_stops_one_open_per_line"
    add_check_constraint :line_stops, "restarted_at IS NULL OR restarted_at >= stopped_at", name: "line_stops_restart_after_stop"
  end
end
