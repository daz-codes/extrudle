require "test_helper"

class PurchaseOrderMailerTest < ActionMailer::TestCase
  test "sends the PO as a PDF to the supplier, copied to the sender, who gets the replies (Slice 16b)" do
    order = purchase_orders(:albion_sent)
    suppliers(:albion).update!(email: "sales@albion.example", second_email: "orders@albion.example", contact_name: "Sam Price")
    sender = users(:office)

    mail = PurchaseOrderMailer.with(purchase_order: order, sender:).order
    assert_equal [ "sales@albion.example", "orders@albion.example" ], mail.to
    assert_equal [ sender.email_address ], mail.cc
    assert_equal [ sender.email_address ], mail.reply_to
    assert_equal [ "purchasing@example.com" ], mail.from
    assert_equal "Purchase order PO-00002 from #{Company.name}", mail.subject

    body = mail.text_part&.body&.to_s || mail.body.parts.find { _1.content_type.start_with?("text/plain") }.body.to_s
    assert_includes body, "Hello Sam Price,"
    assert_includes body, "PO-00002 (your ref OC-1182)"
    assert_includes body, "Deliver to: #{Company.name}"
    assert_includes body, sender.name

    pdf = mail.attachments.sole
    assert_equal [ "PO-00002.pdf", "application/pdf" ], [ pdf.filename, pdf.mime_type ]
    assert pdf.body.to_s.start_with?("%PDF")
  end
end
