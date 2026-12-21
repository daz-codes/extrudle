# Clears a delivery query (Slice 16c): the office has sorted out a delivery
# that didn't match its purchase order.
class GoodsReceiptQueriesController < ApplicationController
  require_role :admin, :office

  def destroy
    receipt = GoodsReceipt.find(params[:goods_receipt_id])
    receipt.clear_query!(user: Current.user)
    redirect_to receipt.purchase_order, notice: "The query on the #{l(receipt.received_on, format: "%-d %b")} delivery is cleared.", status: :see_other
  rescue ArgumentError => e
    redirect_to receipt.purchase_order, alert: e.message.upcase_first, status: :see_other
  end
end
