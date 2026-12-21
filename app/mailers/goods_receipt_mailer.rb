# A delivery that doesn't match its purchase order (Slice 16c, Q114): tells
# whoever raised the PO what came in and what the person unloading said.
class GoodsReceiptMailer < ApplicationMailer
  def query
    @receipt = params.fetch(:goods_receipt)
    @order = @receipt.purchase_order
    mail to: @receipt.query_recipient,
         subject: "Delivery query: #{@order.number} from #{@order.supplier.display_name}"
  end
end
