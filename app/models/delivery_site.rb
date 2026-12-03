# A place a customer has orders delivered, e.g. their Cinderford site. An
# order picks one of its customer's sites (3 Dec 2026); without one it goes
# to the customer's own address.
class DeliverySite < ApplicationRecord
  include Deactivatable

  belongs_to :customer
  has_many :sales_orders, dependent: :restrict_with_error

  normalizes :name, with: ->(name) { name.squish }
  normalizes :address, with: ->(address) { address.strip.presence }

  validates :name, presence: true, uniqueness: { scope: :customer_id, message: "is already one of this customer's sites" }

  scope :by_name, -> { order(:name) }

  def to_s = name
end
