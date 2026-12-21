# A purchase order emailed to the supplier (Slice 16b): the PDF attached, sent to
# the supplier's one or two addresses, copied to the person sending it, and
# replies go to them. Sent through PurchaseOrder::Email, never on its own.
class PurchaseOrderMailer < ApplicationMailer
  def order
    @order = params.fetch(:purchase_order)
    @sender = params.fetch(:sender)
    @supplier = @order.supplier

    attachments["#{@order.number}.pdf"] = { mime_type: "application/pdf", content: PurchaseOrderPdf.new(@order, draft: false).render }
    mail to: @supplier.emails, cc: @sender.email_address, reply_to: email_address_with_name(@sender.email_address, @sender.name),
         subject: "Purchase order #{@order.number} from #{Company.name}"
  end
end
