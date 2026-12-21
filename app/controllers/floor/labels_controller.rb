# Reprint a bag's label on the floor (Slice 16d): type or scan the lot code
# (a QR scanner types it and presses Enter), check it's the right bag, print.
class Floor::LabelsController < ApplicationController
  layout "floor"

  def show
    @code = params[:code].to_s.strip
    return if @code.blank?

    @lot = Lot.with_quantity.includes(:material, purchase_order_line: { purchase_order: :supplier }).lookup(@code)
    flash.now[:alert] = "No bag has the code #{@code}. Check it and try again." unless @lot
  end
end
