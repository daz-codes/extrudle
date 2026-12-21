# Goods in: one delivery of one material, as a number of bags. Each bag becomes
# a Lot with a receipt StockMovement.
#
# Against a PO line (the usual case), or without one for opening stock and
# in-house regrind (pass material_id instead).
#
# Each bag is weighed at goods in (the owner, 3 Dec 2026, PLAN.md §11 Q26): pass
# bag_weights, one kg weight per bag, and the delivery is their sum. Without
# them (imports, opening stock) a total weight is split evenly across the bags
# with the largest-remainder method, so the lots add up exactly.
class Stock::Receipt
  include ActiveModel::Model
  include ActiveModel::Attributes
  include ActiveModel::Validations::Callbacks

  MAX_BAGS = 100

  attribute :material_id, :integer
  attribute :received_on, :date, default: -> { Date.current }
  attribute :bags, :integer, default: 1
  attribute :first_bag_no, :string
  attribute :supplier_lot_ref, :string
  attribute :delivery_ref, :string
  attribute :location, :string, default: "on_site"
  attribute :notes, :string
  attribute :quantity_g, :integer
  attribute :quantity_unit, :string, default: "kg"
  # One weight in kg per bag, as typed. Blank entries are ignored.
  attribute :bag_weights, default: -> { [] }
  # Set when the user confirms a delivery much bigger than what's still due.
  attribute :confirm_large_delivery, :boolean, default: false

  # After the attributes, so its quantity_unit= wraps the generated one.
  include EnteredQuantity

  attr_reader :purchase_order_line, :lots
  attr_accessor :user
  # The goods received check (Slice 16c), when receiving through goods in:
  # a GoodsReceipt with who unloaded it, whether it matches and comments.
  attr_reader :goods_receipt

  before_validation :total_the_bag_weights, if: :weighed_bags?
  after_validation :ask_for_bag_weights, if: -> { weighed_bags? && entered_bag_weights.empty? }

  validates :received_on, presence: true, comparison: { less_than_or_equal_to: -> { Date.current }, message: "can't be in the future" }
  validates :bags, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_BAGS }
  validates :location, inclusion: { in: Lot::LOCATIONS.keys }
  validate :material_can_be_received
  validate :po_can_be_received, if: :purchase_order_line
  validate :every_bag_weighs_something
  validate :bag_weights_are_weights, if: :weighed_bags?
  validate :large_delivery_is_confirmed, if: :purchase_order_line
  validate :goods_receipt_is_valid, if: :goods_receipt

  def initialize(purchase_order_line: nil, goods_receipt: nil, **attributes)
    @purchase_order_line = purchase_order_line
    @goods_receipt = goods_receipt
    super(**attributes)
    self.material_id = purchase_order_line.material_id if purchase_order_line
  end

  def material
    @material = nil if @material&.id != material_id
    @material ||= Material.find_by(id: material_id)
  end

  # A delivery more than this many times what's still due needs confirming:
  # over-deliveries are fine (Q27), but 22 t typed for 22 kg is a typo.
  LARGE_DELIVERY_FACTOR = 2

  def purchase_order = purchase_order_line&.purchase_order

  # Setting bag weights (as the goods in form always does) means the bags were
  # weighed, even if none have been entered yet.
  def bag_weights=(weights)
    @weighed_bags = true
    super(Array(weights).map { _1.to_s.strip })
  end

  # The bag weights typed in, without the blanks.
  def entered_bag_weights = bag_weights.reject(&:empty?)

  def weighed_bags? = @weighed_bags == true
  def purchase_order_line_id = purchase_order_line&.id

  # Bag numbers count up from the first one: "939" → "940", "A12" → "A13".
  def bag_numbers
    return Array.new(bags.to_i) if first_bag_no.blank?

    Array.new(bags.to_i).each_with_object([]) { |_, numbers| numbers << (numbers.last&.succ || first_bag_no.strip) }
  end

  # Shown on the form once a large delivery has been flagged (and kept ticked
  # if the form comes back for another reason).
  def large_delivery_needs_confirming? = confirm_large_delivery || (errors.any? && purchase_order_line.present? && large_delivery?)

  def save!
    save || raise(ActiveRecord::RecordInvalid.new(self))
  end

  def save(attempts: 3)
    return false unless valid?

    ActiveRecord::Base.transaction do
      goods_receipt&.update!(purchase_order:, received_on:, user:)
      @lots = create_lots
      purchase_order&.refresh_receipt_status!
    end
    GoodsReceiptMailer.with(goods_receipt:).query.deliver_later if goods_receipt&.query?
    true
  rescue ActiveRecord::RecordNotUnique
    retry if (attempts -= 1).positive?
    raise
  end

  private
    def create_lots
      codes = Lot.next_codes(bags, year: received_on.year)
      weights = weighed_bags? ? bag_weights_g : Allocation.evenly(quantity_g, bags)
      moved_at = received_on == Date.current ? Time.current : received_on.in_time_zone.change(hour: 12)

      codes.zip(weights, bag_numbers).map do |code, weight_g, bag_no|
        lot = Lot.create!(code:, material:, purchase_order_line:, goods_receipt:, supplier_lot_ref:, bag_no:, delivery_ref:,
                          location:, received_on:, initial_g: weight_g, notes:)
        lot.movements.create!(kind: "receipt", quantity_g: weight_g, to_location: location, user:, moved_at:)
        lot
      end
    end

    # Grams per bag, in bag order; nil where the text isn't a weight in kg.
    def bag_weights_g
      entered_bag_weights.map do |text|
        DecimalInput.to_scaled_integer(text, Weight::GRAMS_PER_KG, exact: true)
      rescue DecimalInput::Invalid
        nil
      end
    end

    def total_the_bag_weights
      self.bags = entered_bag_weights.size
      self.quantity_unit = "kg"
      self.quantity_g = bag_weights_g.all? ? bag_weights_g.sum : nil
    end

    # With no bags weighed, one clear message instead of quantity and bag errors.
    def ask_for_bag_weights
      errors.delete(:quantity)
      errors.delete(:quantity_g)
      errors.delete(:bags)
      errors.add(:base, "Enter the weight of each bag")
    end

    def bag_weights_are_weights
      bag_weights_g.each.with_index(1) do |grams, number|
        if grams.nil?
          errors.add(:base, "Bag #{number}: #{entered_bag_weights[number - 1]} isn't a weight in kg")
        elsif !grams.positive?
          errors.add(:base, "Bag #{number} must weigh more than 0 kg")
        end
      end
    end

    # A PO line already fixes the material, so goods still due on a PO can be
    # received after the material is deactivated. Only new stock needs it active.
    def goods_receipt_is_valid
      goods_receipt.assign_attributes(purchase_order:, received_on:)
      return if goods_receipt.valid?

      goods_receipt.errors.each { |error| errors.add(:base, error.full_message) }
    end

    def material_can_be_received
      if material.nil?
        errors.add(:material_id, :blank)
      elsif !material.active? && purchase_order_line.nil?
        errors.add(:material_id, "is inactive")
      end
    end

    def po_can_be_received
      return if purchase_order.receivable?

      errors.add(:base, "#{purchase_order.number} is #{purchase_order.status.humanize.downcase}, so goods can't be received against it")
    end

    def every_bag_weighs_something
      return if weighed_bags? || errors.include?(:quantity) || errors.include?(:bags) || quantity_g.nil?

      errors.add(:quantity, "is too small to split into #{bags} bags") if quantity_g < bags.to_i
    end

    def large_delivery?
      quantity_g.present? && quantity_g > purchase_order_line.outstanding_g * LARGE_DELIVERY_FACTOR
    end

    def large_delivery_is_confirmed
      return if errors.include?(:quantity) || confirm_large_delivery || !large_delivery?

      due = purchase_order_line.outstanding_g
      errors.add(:quantity, due.zero? ? "is more than was ordered: this line has all been received. Tick the box below if it's right" :
        "is more than double the #{Weight.format_kg(due)} still due. Check the unit, then tick the box below if it's right")
    end
end
