class MaterialCategory < ApplicationRecord
  has_many :materials, dependent: :restrict_with_error

  # Three lists (§11 Q99): what feeds the extruders (virgin polymer, PCW,
  # regrind), laminates put on the sheet (PE film), and additives.
  KINDS = { "feedstock" => "Extruder feed stock", "laminate" => "Laminates", "additive" => "Additives" }.freeze
  enum :kind, KINDS.keys.index_with(&:itself), default: :feedstock, validate: true

  normalizes :name, with: ->(n) { n.squish }

  validates :name, presence: true, uniqueness: { case_sensitive: false }
  validates :position, numericality: { only_integer: true }
  validate :name_not_another_material

  # Feed stock, then laminates, then additives, each in display order.
  scope :ordered, -> { in_order_of(:kind, KINDS.keys).order(:position, :name) }

  # Stu's list has no sub categories (Daz, 21 Dec 2026): each category is bought
  # and stocked as one material of the same name, made and renamed with it.
  after_create :create_material
  after_update :update_material, if: -> { saved_change_to_name? || saved_change_to_kind? }

  def self.kind_label(kind) = KINDS.fetch(kind.to_s)

  # Virgin polymer, laminates and additives are virgin; rPET and regrinds recycled.
  def self.origin_for(name, kind) = kind.to_s == "feedstock" && !name.to_s.match?(/virgin/i) ? "recycled" : "virgin"

  # The material this category is bought and stocked as.
  def material = materials.find { _1.name.casecmp?(name) }

  def to_s = name

  private
    def name_not_another_material
      clash = Material.where("LOWER(name) = ?", name.to_s.downcase).where.not(material_category_id: id).exists?
      errors.add(:name, "is already a material in another category") if clash
    end

    def create_material
      return if Material.exists?([ "LOWER(name) = ?", name.downcase ])

      materials.create!(name:, origin: self.class.origin_for(name, kind))
    end

    def update_material
      own = materials.where("LOWER(name) = ?", name_before_last_save.to_s.downcase).first
      own ? own.update!(name:, origin: self.class.origin_for(name, kind)) : create_material
    end
end
