require "test_helper"

class PurchaseOrderEmailTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  # A mail server that turns the email away.
  class RefusingDelivery
    def initialize(*) = nil
    def deliver!(*) = raise(Errno::ECONNREFUSED, "smtp.example.com")
  end
  ActionMailer::Base.add_delivery_method :refusing, RefusingDelivery

  # The server may have accepted the message before the client timed out.
  class LostReply
    def initialize(*) = nil

    def deliver!(*)
      raise "Missing delivery record" unless PurchaseOrderEmail.pending.exists?
      raise "SMTP inside a transaction" if PurchaseOrder.current_transaction.open?

      raise Net::ReadTimeout
    end
  end
  ActionMailer::Base.add_delivery_method :lost_reply, LostReply

  setup { suppliers(:pacific).update!(email: "sales@pacific.example") }

  def email(order = purchase_orders(:pacific_draft)) = PurchaseOrder::Email.new(order, sender: users(:office))

  test "emailing a draft marks it as sent and records when, to whom and by whom (Slice 16b)" do
    order = purchase_orders(:pacific_draft)
    assert_emails 1 do
      assert email(order).deliver
    end
    order.reload
    assert order.sent?
    assert_not_nil order.sent_at
    assert_equal [ "sales@pacific.example", users(:office) ], [ order.emailed_to, order.emailed_by ]
    assert_in_delta Time.current, order.emailed_at, 5
    assert_not_includes ActionMailer::Base.deliveries.last.attachments.sole.body.to_s, "DRAFT", "the PDF is the sent one"
  end

  test "a sent PO can be emailed again" do
    suppliers(:albion).update!(email: "sales@albion.example")
    order = purchase_orders(:albion_sent)
    assert_emails(1) { assert email(order).deliver }
    assert order.reload.sent?
  end

  test "nothing is sent or changed when it can't be emailed" do
    assert_no_emails do
      suppliers(:pacific).update!(email: "")
      sending = email
      assert_not sending.deliver
      assert_match "Pacific Resin Exports has no email address", sending.error

      suppliers(:pacific).update!(email: "sales@pacific.example")
      purchase_orders(:pacific_draft).lines.delete_all
      assert_match "Add at least one line", email.tap(&:deliver).error

      assert_match "received, so it can't be emailed", email(purchase_orders(:albion_received)).tap(&:deliver).error
    end
    assert purchase_orders(:pacific_draft).reload.draft?
  end

  test "says so when email isn't set up" do
    ActionMailer::Base.perform_deliveries = false
    sending = email
    assert_not sending.deliver
    assert_match "Email isn't set up yet", sending.error
    assert purchase_orders(:pacific_draft).reload.draft?
  ensure
    ActionMailer::Base.perform_deliveries = true
  end

  test "an ambiguous send blocks retries until someone confirms the outcome" do
    PurchaseOrderMailer.delivery_method = :lost_reply
    order = purchase_orders(:pacific_draft)
    sending = email(order)
    assert_not sending.deliver
    assert_match "Check with the supplier", sending.error
    assert order.reload.draft?
    assert_nil order.emailed_at
    attempt = order.email_attempts.sole
    assert attempt.uncertain?

    PurchaseOrderMailer.delivery_method = :test
    assert_no_emails { assert_not email(order).deliver }
    assert_not order.reload.editable?
    attempt.finish!(:failed, by: users(:admin))
    assert order.reload.editable?
    assert_emails(1) { assert email(order).deliver }
    assert order.reload.sent?
  ensure
    PurchaseOrderMailer.delivery_method = :test
  end

  test "a pending send can only be resolved manually after ten minutes" do
    order = purchase_orders(:pacific_draft)
    attempt = order.email_attempts.create!(sender: users(:office), recipients: "sales@pacific.example")
    assert_raises(ArgumentError) { attempt.finish!(:sent, by: users(:admin)) }
    travel 11.minutes
    attempt.finish!(:sent, by: users(:admin))
    assert order.reload.sent?
    assert_equal users(:office), order.emailed_by
    assert_equal users(:admin), attempt.reload.resolved_by
    assert_raises(ArgumentError) { attempt.finish!(:failed, by: users(:admin)) }
  end

  test "if the mail server turns it away, the PO stays a draft" do
    PurchaseOrderMailer.delivery_method = :refusing
    order = purchase_orders(:pacific_draft)
    sending = email(order)
    assert_not sending.deliver
    assert_match "couldn't be sent", sending.error
    assert order.email_attempts.sole.failed?
    order.reload
    assert order.draft?
    assert_nil order.emailed_at
  ensure
    PurchaseOrderMailer.delivery_method = :test
  end
end
