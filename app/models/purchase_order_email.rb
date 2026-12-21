# One attempt per supplier email. An interrupted send may already have reached
# the supplier, so never retry it automatically.
class PurchaseOrderEmail < ApplicationRecord
  belongs_to :purchase_order
  belongs_to :sender, class_name: "User"
  belongs_to :resolved_by, class_name: "User", optional: true

  enum :status, { pending: "pending", uncertain: "uncertain", sent: "sent", failed: "failed" }
  scope :unresolved, -> { where(status: %i[ pending uncertain ]) }

  # Allow recovery if the process died between reserving and recording delivery.
  def needs_confirmation?
    uncertain? || (pending? && created_at <= 10.minutes.ago)
  end

  def finish!(outcome, by: nil)
    purchase_order.with_lock do
      reload
      if by
        raise ArgumentError, "This email no longer needs confirmation." unless needs_confirmation?
      elsif !pending?
        raise ArgumentError, "This email was already resolved."
      end

      update!(status: outcome, resolved_by: by)
      if sent?
        purchase_order.assign_attributes(status: :sent, sent_at: created_at) if purchase_order.draft?
        purchase_order.update!(emailed_at: created_at, emailed_to: recipients, emailed_by: sender)
      end
    end
  end
end
