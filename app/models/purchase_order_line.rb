class PurchaseOrderLine < ApplicationRecord
  include ScaledAttributes
  include EnteredQuantity

  belongs_to :purchase_order, inverse_of: :lines
  belongs_to :material
  has_many :lots, dependent: :restrict_with_error

  # In the PO's currency, per tonne. Working assumption, see PLAN.md §11 Q20.
  scaled_attribute :price_per_tonne, column: :price_per_tonne_mills, scale: Money::MILLS, pad: true
  # Bought by the pallet (Slice 16a): pallets × kg per pallet gives the quantity,
  # and wins over a total typed in. Both blank for a line bought by weight alone.
  scaled_attribute :per_pallet_kg, column: :per_pallet_g, scale: Weight::GRAMS_PER_KG

  MAX_PALLETS = 1_000

  # Each line has its own delivery date, the PO's expected date unless given,
  # and comments printed on the PO (Daz, 23 Dec 2026).
  normalizes :notes, with: ->(notes) { notes.strip.presence }
  before_validation { self.expected_on ||= purchase_order&.expected_on }
  validates :expected_on, presence: true

  validates :pallets, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_PALLETS }, allow_nil: true
  validates :per_pallet_g, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validate :pallets_and_weight_together
  before_validation :quantity_from_pallets

  validates :price_per_tonne_mills, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :material_can_be_bought, if: -> { new_record? || will_save_change_to_material_id? }
  validate :order_is_editable

  delegate :currency, :supplier, to: :purchase_order

  # quantity × price per tonne, rounded half up to the nearest penny/cent.
  # Integer maths only (Money.cents_for: grams × mills/tonne). Each line is rounded
  # on its own and the PO total is the sum of the lines, as on the printed PO.
  def total_cents
    return nil if quantity_g.nil? || price_per_tonne_mills.nil?

    Money.cents_for(quantity_g, price_per_tonne_mills)
  end

  # Weight delivered against this line: what each lot weighed when it arrived.
  def received_g
    lots.loaded? ? lots.sum(&:initial_g) : lots.sum(:initial_g)
  end

  def outstanding_g
    [ quantity_g.to_i - received_g, 0 ].max
  end

  def fully_received?
    received_g >= quantity_g.to_i
  end

  def by_pallet? = pallets.present? && per_pallet_g.present?

  # Pallets (units) still to come, for a line bought by the pallet; nil otherwise.
  # Each bag received is one unit.
  def outstanding_units
    [ pallets - (lots.loaded? ? lots.size : lots.count), 0 ].max if by_pallet?
  end

  private
    def quantity_from_pallets
      return unless by_pallet?

      @quantity_input = nil # a total typed in as well is ignored
      self.quantity_g = pallets * per_pallet_g
    end

    def pallets_and_weight_together
      if pallets.present? && per_pallet_g.nil? && !errors.include?(:per_pallet_kg)
        errors.add(:per_pallet_kg, "is needed with the number of pallets")
      elsif per_pallet_g.present? && pallets.nil? && !errors.include?(:pallets)
        errors.add(:pallets, "are needed with the weight per pallet")
      end
    end

    def material_can_be_bought
      return unless material

      errors.add(:material, "is made in-house, so it can't be bought") if material.internal?
      errors.add(:material, "is inactive") unless material.active?
    end

    def order_is_editable
      return if purchase_order.nil? || purchase_order.editable?

      errors.add(:base, "#{purchase_order.number} is #{purchase_order.status_label.downcase}. Take it back to draft to change it.")
    end
end
