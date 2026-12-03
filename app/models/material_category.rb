class MaterialCategory < ApplicationRecord
  has_many :materials, dependent: :restrict_with_error

  # Three lists (§11 Q99): what feeds the extruders (virgin polymer, PCW,
  # regrind), laminates put on the sheet (PE film), and additives.
  KINDS = { "feedstock" => "Extruder feed stock", "laminate" => "Laminates", "additive" => "Additives" }.freeze
  enum :kind, KINDS.keys.index_with(&:itself), default: :feedstock, validate: true

  normalizes :name, with: ->(n) { n.squish }

  validates :name, presence: true, uniqueness: { case_sensitive: false }
  validates :position, numericality: { only_integer: true }

  # Feed stock, then laminates, then additives, each in display order.
  scope :ordered, -> { in_order_of(:kind, KINDS.keys).order(:position, :name) }

  def self.kind_label(kind) = KINDS.fetch(kind.to_s)

  def to_s = name
end
