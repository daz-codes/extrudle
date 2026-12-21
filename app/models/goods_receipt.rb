# The goods received check for one delivery (Slice 16c, the GRN tab of the
# production manager's PO template): who unloaded it, whether it matches the
# purchase order, and comments. Units and weight are its bags (lots), never
# stored here. Made by Stock::Receipt with the lots, through goods in.
#
# A delivery that doesn't match is a query: the person who raised the PO is
# emailed (Q114), and the PO shows "Query" until the office clears it.
class GoodsReceipt < ApplicationRecord
  belongs_to :purchase_order
  belongs_to :user, optional: true
  belongs_to :query_cleared_by, class_name: "User", optional: true
  has_many :lots, dependent: :restrict_with_error

  normalizes :unloaded_by, with: ->(name) { name.squish.presence }
  normalizes :comments, with: ->(text) { text.strip.presence }

  validates :received_on, presence: true
  validates :unloaded_by, presence: { message: "is needed: who unloaded the delivery?" }
  validates :matches_po, inclusion: { in: [ true, false ], message: "needs an answer: does the delivery match the purchase order?" }
  validates :comments, presence: { message: "are needed to say what doesn't match" }, if: -> { matches_po == false }

  scope :queries, -> { where(matches_po: false, query_cleared_at: nil) }
  scope :latest_first, -> { order(received_on: :desc, id: :desc) }

  def query? = matches_po == false && query_cleared_at.nil?

  def units = lots.size
  def total_g = lots.sum(&:initial_g)

  def clear_query!(user:)
    raise ArgumentError, "this delivery isn't a query" unless query?

    update!(query_cleared_at: Time.current, query_cleared_by: user)
  end

  # Who hears about a delivery that doesn't match (Q114): whoever raised the PO,
  # else the company's purchasing address.
  def query_recipient
    raiser = purchase_order.raised_by
    raiser&.active? ? raiser.email_address : Company.details[:email]
  end
end
