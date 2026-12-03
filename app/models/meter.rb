# An electricity meter read every day: one per line, the crystallisers and the
# whole site, as on the production manager's sheet (Slice 15). A meter on a line counts towards
# that line's kWh per kg.
class Meter < ApplicationRecord
  include Deactivatable

  STANDARD = [ [ "D1", "D1" ], [ "D2", "D2" ], [ "D1 crystalliser", "D1" ], [ "D2 crystalliser", "D2" ], [ "Total site", nil ] ].freeze

  belongs_to :line, optional: true
  has_many :readings, class_name: "MeterReading", dependent: :restrict_with_error

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, uniqueness: true

  scope :ordered, -> { order(:position, :name) }

  def to_s = name

  # The standard meters, linked to lines with the same names where they exist.
  def self.seed_standard!
    STANDARD.each_with_index do |(name, line_name), index|
      meter = find_or_create_by!(name:) { _1.position = index + 1 }
      meter.update!(line: Line.find_by(name: line_name)) if meter.line.nil? && line_name && Line.exists?(name: line_name)
    end
  end
end
