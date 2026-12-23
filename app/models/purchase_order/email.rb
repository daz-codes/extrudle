# Reserve the order before sending. SMTP runs outside the write transaction.
# Only a completed PO (status "sent") can be emailed: Mark as completed locks it
# first, then Email to supplier sends it (Daz, 23 Dec 2026).
class PurchaseOrder::Email
  DELIVERY_ERRORS = [ Net::SMTPError, Timeout::Error, IOError, SocketError,
                      SystemCallError, OpenSSL::SSL::SSLError ].freeze

  attr_reader :order, :sender, :error, :recipients

  def initialize(order, sender:, previous_attempt: nil)
    @order = order
    @sender = sender
    @previous_attempt = previous_attempt
  end

  def self.sendable?(order) = order.sent?

  def deliver
    attempt = reserve
    return false unless attempt

    begin
      PurchaseOrderMailer.with(purchase_order: order, sender:).order.deliver_now
    rescue *DELIVERY_ERRORS => e
      Rails.error.report(e, handled: true, context: { purchase_order: order.number })
      if e.is_a?(Errno::ECONNREFUSED) || e.is_a?(SocketError) || e.is_a?(Net::OpenTimeout)
        attempt.finish!(:failed)
        @error = "The email to #{recipients.to_sentence} couldn't be sent. Check the mail server before trying again."
      else
        attempt.finish!(:uncertain)
        @error = "Email delivery couldn't be confirmed. Check with the supplier before sending again."
      end
      return false
    end

    attempt.finish!(:sent)
    true
  end

  private
    def reserve
      order.with_lock do
        @recipients = order.supplier.emails
        @error = problem
        next if @error

        order.email_attempts.create!(sender:, recipients: recipients.join(", "))
      end
    end

    def problem
      if order.unresolved_email
        "Check the previous email's delivery before sending again."
      elsif @previous_attempt && @previous_attempt != order.email_attempts.maximum(:id).to_i.to_s
        "Another email was attempted. Reload the order and check its delivery before sending again."
      elsif !ApplicationMailer.sending?
        "Email isn't set up yet. Download the PDF and email it yourself."
      elsif !self.class.sendable?(order)
        order.draft? ? "Mark #{order.number} as completed before emailing it." : "#{order.number} is #{order.status_label.downcase}, so it can't be emailed."
      elsif !order.supplier.active?
        "#{order.supplier.display_name} is inactive."
      elsif recipients.empty?
        "#{order.supplier.display_name} has no email address. Add one to the supplier first."
      end
    end
end
