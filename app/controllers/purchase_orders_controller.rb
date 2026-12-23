class PurchaseOrdersController < ApplicationController
  require_role :admin, :office
  before_action :set_purchase_order, except: %i[ index new create ]

  around_action :guard_email_delivery, only: %i[ update mark_sent back_to_draft cancel reopen ]

  STATUS_FILTERS = { "active" => "Open", "all" => "All" }.merge(PurchaseOrder::STATUS_LABELS).freeze

  def index
    @status = STATUS_FILTERS.key?(params[:status]) ? params[:status] : "active"
    @query = params[:q].to_s.strip.presence
    @supplier = Supplier.find_by(id: params[:supplier]) if params[:supplier].present?

    orders = PurchaseOrder.includes(:supplier, :goods_receipts, lines: :material).search(@query)
    orders = orders.where(supplier: @supplier) if @supplier
    @purchase_orders = case @status
    when "active" then orders.active.or(orders.with_queries)
    when "all" then orders
    else orders.where(status: @status)
    end.by_expected_date
  end

  def show
    respond_to do |format|
      format.html { @line = new_line if @purchase_order.editable? }
      format.pdf do
        send_data PurchaseOrderPdf.new(@purchase_order).render, type: "application/pdf", disposition: "inline",
                  filename: "#{@purchase_order.number}#{"-draft" if @purchase_order.draft?}.pdf"
      end
    end
  end

  def new
    @purchase_order = PurchaseOrder.new(supplier_id: params[:supplier], expected_on: 2.weeks.from_now.to_date)
  end

  def create
    @purchase_order = PurchaseOrder.new(purchase_order_params)
    @purchase_order.raised_by = Current.user

    if @purchase_order.save_with_number
      redirect_to @purchase_order, notice: "#{@purchase_order.number} was created. Add its lines below."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
    redirect_to @purchase_order, alert: not_editable_message unless @purchase_order.editable?
  end

  def update
    return redirect_to(@purchase_order, alert: not_editable_message) unless @purchase_order.editable?

    if @purchase_order.update(purchase_order_params)
      redirect_to @purchase_order, notice: "#{@purchase_order.number} was updated."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def mark_sent
    notice = if ApplicationMailer.sending? && @purchase_order.supplier.emails.any?
      "#{@purchase_order.number} is completed. Press Email to supplier to send it."
    else
      "#{@purchase_order.number} is completed. Download the PDF to email it."
    end
    transition(:mark_sent!, notice)
  end

  # Slice 16b: sends a completed PO's PDF to the supplier.
  def email
    email = PurchaseOrder::Email.new(@purchase_order, sender: Current.user, previous_attempt: params.fetch(:previous_attempt, "0"))
    if email.deliver
      redirect_to @purchase_order, status: :see_other,
        notice: "#{@purchase_order.number} was emailed to #{email.recipients.to_sentence}, with a copy to you."
    else
      redirect_to @purchase_order, alert: email.error, status: :see_other
    end
  end

  def resolve_email
    attempt = @purchase_order.email_attempts.find(params[:attempt_id])
    outcome = params.expect(:outcome)
    raise ActionController::BadRequest unless %w[ sent failed ].include?(outcome)

    attempt.finish!(outcome, by: Current.user)
    redirect_to @purchase_order, notice: "Email delivery recorded. No further email was sent.", status: :see_other
  rescue ArgumentError => e
    redirect_to @purchase_order, alert: e.message, status: :see_other
  end

  def back_to_draft
    transition(:back_to_draft!, "#{@purchase_order.number} is back to draft. Send it again once it's changed.")
  end

  def cancel
    transition(:cancel!, "#{@purchase_order.number} was cancelled.")
  end

  def close_short
    transition(:close_short!, "#{@purchase_order.number} is closed. Nothing more is expected against it.")
  end

  def reopen
    transition(:reopen!, "#{@purchase_order.number} was reopened as a draft.")
  end

  private
    def guard_email_delivery
      @purchase_order.with_lock do
        if @purchase_order.unresolved_email
          redirect_to @purchase_order, alert: "Check email delivery before changing the order.", status: :see_other
        else
          yield
        end
      end
    end

    def set_purchase_order
      @purchase_order = PurchaseOrder.includes(:raised_by, :emailed_by, goods_receipts: [ :query_cleared_by, { lots: :material } ],
                                               lines: [ :lots, { material: %i[ material_category supplier ] } ]).find(params[:id])
    end

    def purchase_order_params
      permitted = %i[ expected_on supplier_ref incoterm payment_terms deliver_to notes ]
      permitted += %i[ supplier_id currency ] if @purchase_order.nil? || @purchase_order.lines.none?
      params.expect(purchase_order: permitted)
    end

    # The Add a line form: blank, or a copy of another line (Copy, for buying
    # several containers at once). Not linked, so it stays out of @purchase_order.lines.
    def new_line
      source = @purchase_order.lines.find { _1.id.to_s == params[:copy].to_s } if params[:copy].present?
      PurchaseOrderLine.new(expected_on: @purchase_order.expected_on,
                            **source&.attributes&.slice("material_id", "quantity_g", "price_per_tonne_mills", "pallets", "per_pallet_g", "expected_on", "notes").to_h.symbolize_keys)
    end

    def transition(action, notice)
      @purchase_order.public_send(action)
      redirect_to @purchase_order, notice:, status: :see_other
    rescue ArgumentError => e
      redirect_to @purchase_order, alert: e.message.upcase_first, status: :see_other
    end

    def not_editable_message
      "#{@purchase_order.number} is #{@purchase_order.status_label.downcase}, so it can't be changed."
    end
end
