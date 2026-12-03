# Daily output and meter readings from before the app kept production logs
# (Slice 15): the production manager's monthly production outputs sheet, one row per day.
#
#   Date,D1 (kg),D2 (kg),D1 (kWh),D2 (kWh),D1 crystalliser (kWh),…
#
# Line columns are "<line> (kg)" and meter columns "<meter> (kWh)". Importing
# the same day again updates it; a blank cell leaves it alone. A day with reels
# in the app shows the reels, not the imported figure.
class Import::ProductionHistory < Import::Base
  column :day, label: "Date", required: true, aliases: %w[ date production_day ], example: "01/11/2026", hint: "The production day."

  def self.description = "One row per day: a \"D1 (kg)\" column for each line and a \"Total site (kWh)\" column for each meter. Importing a day again updates it."

  def self.template_headers = super + Line.active.ordered.map { "#{_1.name} (kg)" } + Meter.active.ordered.map { "#{_1.name} (kWh)" }
  def self.template_example = super + Line.active.ordered.map { "12500" } + Meter.active.ordered.map { "5800" }

  private
    # "d1_kg" → "line:7", "d1_crystalliser_kwh" → "meter:3"
    def extra_column(key)
      if (name = key[/\A(.+)_kg\z/, 1]) && (line = Line.all.detect { self.class.normalise(_1.name) == name })
        "line:#{line.id}"
      elsif (name = key[/\A(.+)_kwh\z/, 1]) && (meter = Meter.all.detect { self.class.normalise(_1.name) == name })
        "meter:#{meter.id}"
      end
    end

    def import_row(values)
      day = date(require_value(values, "day", "Date"), "Date")
      actions = values.except("day").map do |key, text|
        kind, id = key.split(":")
        kind == "line" ? save_output(id, day, text) : save_reading(id, day, text)
      end
      action = actions.include?(:created) ? :created : (actions.include?(:updated) ? :updated : :unchanged)
      [ day.strftime("%a %-d %b %Y"), action ]
    end

    def save_output(line_id, day, text)
      output = DailyOutput.find_or_initialize_by(line_id:, day:)
      output.output_kg = text
      upsert(output)
    end

    def save_reading(meter_id, day, text)
      reading = MeterReading.find_or_initialize_by(meter_id:, day:)
      reading.kwh = text
      upsert(reading)
    end

    def upsert(record)
      action = record.new_record? ? :created : (record.changed? ? :updated : :unchanged)
      record.save!
      action
    end
end
