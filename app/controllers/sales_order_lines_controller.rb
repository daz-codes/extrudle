class SalesOrderLinesController < ApplicationController
  require_role :admin, :office
  before_action :set_sales_order
  before_action :require_editable_order
  before_action :set_line, only: %i[ edit update destroy ]

  def create
    @line = @sales_order.lines.build(line_params)

    if @line.save
      planned = plan(@line, Line.active.find_by(id: params[:line_id]))
      redirect_to @sales_order, notice: "Added #{@line.product_spec} to #{@sales_order.number}#{planned}.", alert: @plan_problem
    else
      @sales_order.lines.reset
      render "sales_orders/show", status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @line.update(line_params)
      plan(@line)
      redirect_to @sales_order, notice: "Line for #{@line.product_spec} was updated.", alert: @plan_problem
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    Schedule::AutoPlan.new(@line).unplan
    if @line.destroy
      redirect_to @sales_order, notice: "Removed #{@line.product_spec} from #{@sales_order.number}.", status: :see_other
    else
      redirect_to @sales_order, alert: "#{@line.product_spec} is on the planner. Take it off the plan first.", status: :see_other
    end
  end

  private
    # Puts the line on the plan (Schedule::AutoPlan): " on line D2 from Mon 7 Dec 06:00", or
    # nothing if it couldn't, with the reason in @plan_problem.
    def plan(order_line, line = nil)
      Schedule::AutoPlan.new(order_line, line:).call
      job = order_line.schedule_blocks.order(:starts_at).last
      " on line #{job.line.name} from #{helpers.plan_time(job.reload.starts_at)}" if job && line
    rescue Schedule::Error => e
      @plan_problem = "It isn't on the plan: #{e.message}. Add it from the planner."
      nil
    end

    def set_sales_order
      @sales_order = SalesOrder.find(params[:sales_order_id])
    end

    def require_editable_order
      redirect_to @sales_order, alert: "This order can't be changed any more.", status: :see_other unless @sales_order.editable?
    end

    def set_line
      @line = @sales_order.lines.find(params[:id])
    end

    def line_params
      params.expect(sales_order_line: %i[ product_spec_id quantity customer_batch_no price_per_tonne ])
    end
end
