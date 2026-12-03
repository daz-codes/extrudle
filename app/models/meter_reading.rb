# The kWh a meter used on one production day (Slice 15), stored in watt-hours
# so it stays a whole number. Typed in kWh with up to 3 decimal places.
class MeterReading < ApplicationRecord
  include ScaledAttributes

  WH_PER_KWH = 1_000

  belongs_to :meter
  belongs_to :user, optional: true

  scaled_attribute :kwh, column: :energy_wh, scale: WH_PER_KWH

  validates :day, presence: true, uniqueness: { scope: :meter_id }
  validates :energy_wh, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :not_a_future_day

  private
    def not_a_future_day
      errors.add(:day, "can't be in the future") if day && day > ProductionDay.for(Time.current)
    end
end
