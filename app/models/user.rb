class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy

  enum :role, { admin: "admin", office: "office", floor: "floor" }, default: :office, validate: true

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  normalizes :name, with: ->(n) { n.squish }

  validates :name, presence: true
  validates :email_address, presence: true, uniqueness: true
  validates :password, length: { minimum: 8 }, allow_nil: true
  validates :sign_in_anywhere, absence: { message: "is only for admins" }, unless: :admin?

  scope :active, -> { where(active: true) }
  scope :by_name, -> { order(:name) }

  # Office and admin users can see the back-office screens; floor users only see /floor.
  def office_access?
    admin? || office?
  end

  def initials
    name.split.map(&:first).join.upcase
  end

  # Everything that records who did it. A user with any of this can only be
  # deactivated, so the records keep their name; one with none (a mistake or a
  # test account) can be deleted.
  HISTORY = [
    [ "StockMovement", :user_id, "stock movement", "stock movements" ],
    [ "ProductionRun", :started_by_id, "production log started", "production logs started" ],
    [ "ProductionRun", :finished_by_id, "production log finished", "production logs finished" ],
    [ "Reel", :user_id, "reel", "reels" ],
    [ "RunCheck", :user_id, "check", "checks" ],
    [ "MaterialLoad", :user_id, "material load", "material loads" ],
    [ "DeliveryNote", :dispatched_by_id, "delivery note dispatched", "delivery notes dispatched" ],
    [ "SageExport", :created_by_id, "Sage export", "Sage exports" ],
    [ "PlanDraft", :started_by_id, "draft plan", "draft plans" ],
    [ "Device", :approved_by_id, "computer approved", "computers approved" ],
    [ "Device", :revoked_by_id, "computer revoked", "computers revoked" ],
    [ "BackupCheck", :requested_by_id, "backup check", "backup checks" ],
    [ "MeterReading", :user_id, "meter reading", "meter readings" ],
    [ "FloorSwap", :user_id, "move on the floor plan", "moves on the floor plan" ],
    [ "PurchaseOrderEmail", :sender_id, "purchase order email attempt", "purchase order email attempts" ],
    [ "PurchaseOrderEmail", :resolved_by_id, "purchase order email checked", "purchase order emails checked" ],
    [ "PurchaseOrder", :raised_by_id, "purchase order raised", "purchase orders raised" ],
    [ "PurchaseOrder", :emailed_by_id, "purchase order emailed", "purchase orders emailed" ],
    [ "GoodsReceipt", :user_id, "delivery received", "deliveries received" ],
    [ "GoodsReceipt", :query_cleared_by_id, "delivery query cleared", "delivery queries cleared" ]
  ].freeze

  # e.g. ["12 stock movements", "1 production log started"]
  def history
    HISTORY.filter_map do |model, column, one, many|
      count = model.constantize.where(column => id).count
      "#{count} #{count == 1 ? one : many}" if count.positive?
    end
  end

  def deletable? = history.empty?

  # Deletes the user and their sign-in sessions, unless they have history.
  def destroy_unless_used
    if deletable?
      destroy
    else
      errors.add(:base, "#{name} has #{history.to_sentence}, so they can't be deleted. Deactivate them instead.")
      false
    end
  end
end
