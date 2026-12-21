# Emails a purchase order to its supplier (Slice 16b; answers Q24). A draft is
# marked as sent first, so the PDF isn't marked DRAFT; if the email can't be
# sent, nothing changes. A sent PO can be emailed again.
#
#   PurchaseOrder::Email.new(order, sender: Current.user).deliver  # => true, or false with #error
class PurchaseOrder::Email
  # What goes wrong talking to the mail server, as opposed to a bug.
  DELIVERY_ERRORS = [ Net::SMTPError, Net::OpenTimeout, Net::ReadTimeout, Timeout::Error, IOError, SocketError,
                      SystemCallError, OpenSSL::SSL::SSLError ].freeze

  attr_reader :order, :sender, :error

  def initialize(order, sender:)
    @order = order
    @sender = sender
  end

  def self.sendable?(order) = order.sent? || (order.draft? && order.lines.any?)

  def recipients = order.supplier.emails

  def deliver
    @error = problem
    return false if @error

    PurchaseOrder.transaction do
      order.mark_sent! if order.draft?
      order.update!(emailed_at: Time.current, emailed_to: recipients.join(", "), emailed_by: sender)
      PurchaseOrderMailer.with(purchase_order: order, sender:).order.deliver_now
    end
    true
  rescue *DELIVERY_ERRORS => e
    Rails.error.report(e, handled: true, context: { purchase_order: order.number })
    order.reload
    @error = "The email to #{recipients.to_sentence} couldn't be sent (#{e.message.squish.truncate(120)}). " \
             "Nothing has changed: try again, or download the PDF and email it yourself."
    false
  end

  private
    def problem
      if !ApplicationMailer.sending?
        "Email isn't set up yet. Download the PDF and email it yourself."
      elsif !self.class.sendable?(order)
        order.draft? ? "Add at least one line before emailing #{order.number}." : "#{order.number} is #{order.status.humanize.downcase}, so it can't be emailed."
      elsif !order.supplier.active?
        "#{order.supplier.display_name} is inactive."
      elsif recipients.empty?
        "#{order.supplier.display_name} has no email address. Add one to the supplier first."
      end
    end
end
