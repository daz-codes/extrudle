# A line's output for one production day brought in from the production manager's spreadsheet
# (Import::ProductionHistory), for the days before production logs were kept
# in the app. A day with reels in the app uses the reels instead (ProductionOutput).
class DailyOutput < ApplicationRecord
  include ScaledAttributes

  belongs_to :line

  scaled_attribute :output_kg, column: :output_g, scale: Weight::GRAMS_PER_KG

  validates :day, presence: true, uniqueness: { scope: :line_id }
  validates :output_g, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
