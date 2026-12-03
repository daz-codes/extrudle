# Production reports (Slice 15): energy meters and their daily readings, and
# daily output brought in from the production manager's spreadsheet for the days before the app
# kept logs. Output in the app comes from the reels; daily_outputs only fills
# days without any reels.
class CreateProductionReports < ActiveRecord::Migration[8.1]
  def change
    create_table :meters do |t|
      t.string :name, null: false
      t.references :line, foreign_key: true
      t.integer :position, default: 0, null: false
      t.boolean :active, default: true, null: false
      t.timestamps
    end
    add_index :meters, :name, unique: true

    # One reading per meter per production day: the kWh used that day, in Wh.
    create_table :meter_readings do |t|
      t.references :meter, null: false, foreign_key: true
      t.date :day, null: false
      t.integer :energy_wh, null: false
      t.references :user, foreign_key: true
      t.timestamps
    end
    add_index :meter_readings, [ :meter_id, :day ], unique: true
    add_check_constraint :meter_readings, "energy_wh >= 0", name: "meter_readings_energy_not_negative"

    create_table :daily_outputs do |t|
      t.references :line, null: false, foreign_key: true
      t.date :day, null: false
      t.integer :output_g, null: false
      t.timestamps
    end
    add_index :daily_outputs, [ :line_id, :day ], unique: true
    add_check_constraint :daily_outputs, "output_g >= 0", name: "daily_outputs_output_not_negative"
  end
end
