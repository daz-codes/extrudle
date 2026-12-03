class ProductSpec < ApplicationRecord
  include Deactivatable
  include ScaledAttributes

  # Columns copied by "Duplicate as new". Identity, revision and timestamps are not copied.
  COPYABLE_ATTRIBUTES = %w[
    customer_id width_mm thickness_micron material_type pe silicone silicone_bp antiblock antiblock_bp antifog_bp
    core_inches core_orientation reel_limit max_diameter_mm max_reel_g pallet_type reels_per_pallet
    label_inside_core packaging_notes customer_part_no customer_tool_no customer_product_code customer_description
  ].freeze

  belongs_to :customer, optional: true
  has_many :line_rates, dependent: :destroy
  has_many :lines, through: :line_rates
  has_many :sales_order_lines, dependent: :restrict_with_error

  enum :material_type, { clear: "clear", laminated: "laminated" }, default: :clear, validate: true
  enum :silicone, { none: "none", underside: "underside", reverse: "reverse", both: "both" },
       default: :none, prefix: :silicone, validate: true
  # PE film laminated on: none, PE Lock or PE peelable (3 Dec 2026).
  enum :pe, { none: "none", lock: "lock", peelable: "peelable" }, default: :none, prefix: :pe, validate: true
  PE_LABELS = { "none" => "None", "lock" => "PE Lock", "peelable" => "PE peelable" }.freeze
  enum :core_orientation, { horizontal: "horizontal", vertical: "vertical" }, default: :horizontal, prefix: :core, validate: true
  enum :reel_limit, { max_diameter: "max_diameter", max_roll_on_side: "max_roll_on_side" }, default: :max_diameter, validate: true
  enum :pallet_type, { euro: "euro", standard: "standard" }, default: :euro, suffix: :pallet, validate: true

  CORE_SIZES = [ 3, 6 ].freeze

  scaled_attribute :silicone_pct, column: :silicone_bp, scale: 100
  # Anti-fog additive, blank for none ("Anti Fog 2%" on the paper plan; §11 Q93).
  scaled_attribute :antifog_pct, column: :antifog_bp, scale: 100
  scaled_attribute :antiblock_pct, column: :antiblock_bp, scale: 100
  scaled_attribute :max_reel_kg, column: :max_reel_g, scale: Weight::GRAMS_PER_KG

  normalizes :code, with: ->(c) { c.strip.upcase }

  validates :code, presence: true
  validates :revision, numericality: { only_integer: true, greater_than: 0 }
  validate :code_and_revision_unique
  validates :width_mm, :thickness_micron, numericality: { only_integer: true, greater_than: 0 }
  validates :core_inches, inclusion: { in: CORE_SIZES }
  validates :max_diameter_mm, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :max_diameter_mm, presence: true, if: :max_diameter?
  validates :reels_per_pallet, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :max_reel_g, numericality: { greater_than: 0 }, allow_nil: true
  validates :silicone_bp, presence: true, numericality: { greater_than: 0, less_than_or_equal_to: 10_000 }, unless: :silicone_none?
  validates :antifog_bp, numericality: { greater_than: 0, less_than_or_equal_to: 10_000 }, allow_nil: true
  validates :antifog_bp, presence: { message: "is needed when the spec has anti-fog" }, if: :antifog?
  validates :antiblock_bp, numericality: { greater_than: 0, less_than_or_equal_to: 10_000 }, allow_nil: true
  validates :antiblock_bp, presence: { message: "is needed when the spec has antiblock" }, if: :antiblock?

  # The form hides these fields when they don't apply; drop any stale values.
  # A new spec left without a SKU gets the suggested one (ProductSpec::Sku).
  before_validation(on: :create) { self.code = suggested_sku if code.blank? }
  before_validation { clear_scaled_attribute(:silicone_pct) if silicone_none? }
  before_validation { self.max_diameter_mm = nil if max_roll_on_side? }
  before_validation { clear_scaled_attribute(:antiblock_pct) unless antiblock? }
  before_validation { clear_scaled_attribute(:antifog_pct) unless antifog? }

  scope :by_code, -> { order(:code, :revision) }
  scope :search, ->(q) {
    next all if q.blank?
    like = "%#{sanitize_sql_like(q)}%"
    left_joins(:customer).where(
      "product_specs.code LIKE :q OR product_specs.customer_part_no LIKE :q OR product_specs.customer_product_code LIKE :q " \
      "OR product_specs.customer_description LIKE :q OR customers.name LIKE :q", q: like)
  }


  # Anti-fog is a tick box on the form with a percentage when ticked; it has
  # anti-fog when there's a percentage, unless the box was just unticked.
  def antifog
    @antifog.nil? ? antifog_bp.present? || scaled_attribute_raw_input.key?(:antifog_pct) : @antifog
  end
  alias_method :antifog?, :antifog

  def antifog=(value)
    @antifog = ActiveModel::Type::Boolean.new.cast(value)
  end

  def pe_label = PE_LABELS.fetch(pe)

  def suggested_sku = ProductSpec::Sku.suggest(customer:, width_mm:, thickness_micron:, spec: self)

  # A prefilled, unsaved copy for "Duplicate as new". The user gives it a new code.
  def duplicate
    self.class.new(attributes.slice(*COPYABLE_ATTRIBUTES))
  end

  # Saves the spec and copies source's line rates in one transaction: all or nothing.
  def save_with_line_rates_from(source)
    transaction do
      save!
      if source
        copy_line_rates_from(source)
      end
    end
    true
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
    errors.add(:base, "The line rates could not be copied. Please try again.") if errors.empty?
    false
  end

  # Rates on deactivated lines are not copied.
  # A spec is "used" once an order references it. Used specs are immutable:
  # edits create the next revision instead (see ProductSpec::Revision).
  def used?
    persisted? && sales_order_lines.exists?
  end

  def revisions
    self.class.where(code: code).order(:revision)
  end

  def latest_revision?
    revision == self.class.where(code: code_in_database || code).maximum(:revision)
  end

  def next_revision
    self.class.where(code: code).maximum(:revision).to_i + 1
  end

  def copy_line_rates_from(source)
    source.line_rates.joins(:line).merge(Line.active).each do |rate|
      line_rates.create!(line_id: rate.line_id, kg_per_hour: rate.kg_per_hour)
    end
  end


  # Active lines, plus any inactive line this spec still has a rate on (so it can be seen and removed).
  def lines_for_rates
    Line.active.or(Line.where(id: line_rates.select(:line_id))).ordered
  end

  def rate_for(line)
    line_rates.detect { |rate| rate.line_id == line.id }
  end

  # kg/h on a line: this spec's own rate there, or else the line's default
  # rate (§11 Q89). Nil when neither is set.
  def kg_per_hour_on(line)
    rate_for(line)&.kg_per_hour || line.default_kg_per_hour
  end

  # The paper plan writes the thickness in mm: 250µm as ".250", 1000µm as "1.000".
  def paper_gauge
    mm, micron = thickness_micron.divmod(1_000)
    format("%s.%03d", (mm.zero? ? "" : mm), micron)
  end

  private
    # Reported on the code (the field the user can change), not on the revision.
    def code_and_revision_unique
      return if code.blank? || revision.blank?

      clash = self.class.where(code:, revision:).where.not(id:).exists?
      errors.add(:code, "is already used by another spec") if clash
    end

  public

  def to_s
    revision > 1 ? "#{code} rev #{revision}" : code
  end
end
