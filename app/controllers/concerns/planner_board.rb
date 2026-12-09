# Loads everything the planner board shows, so the page and every Turbo Stream
# update render the same thing. The board shows every line (Daz, 4 Dec 2026):
# the Plan view lists each line's queue side by side, the Week view shows each
# line's timeline. @line is the line the request was about (forms default to it).
module PlannerBoard
  extend ActiveSupport::Concern

  # One line's part of the board.
  LineBoard = Data.define(:line, :blocks, :warnings, :timeline, :queue_start)
  VIEWS = %w[ list week ].freeze

  included do
    helper_method :planner_path_for
  end

  private
    # plan: the plan shown (Schedule::Plan). While a draft exists the live plan
    # is shown read-only (§11 Q52).
    def load_board(line, week_start, plan = Schedule::Plan.current)
      @line = line
      @week_start = week_start
      @view = view_param
      @plan = Schedule::Plan.new(plan.draft).preload_planned!
      @draft = PlanDraft.current
      @read_only = @plan.live? && @draft.present?
      @lines = Line.active.ordered.to_a
      @boards = @lines.map { line_board(_1) }
      board = @boards.detect { _1.line == line } || line_board(line)
      @blocks, @warnings, @timeline, @queue_start = board.blocks, board.warnings, board.timeline, board.queue_start
      @queue_empty = @blocks.none? { !_1.locked? }
      @unplanned = unplanned_order_lines
    end

    def line_board(line)
      blocks = @plan.blocks_for(line).ordered
        .includes(:production_run, { source_block: :production_run },
                  sales_order_line: [ { sales_order: [ :customer, :delivery_site ] }, { product_spec: :line_rates } ]).to_a
      LineBoard.new(line:, blocks:, warnings: Schedule::Warnings.for_line(line, blocks, plan: @plan),
                    timeline: Schedule::Timeline.new(blocks, week_start: @week_start), queue_start: @plan.queue_start(line))
    end

    # The Plan list (default) or the Week timelines.
    def view_param = VIEWS.include?(params[:view]) ? params[:view] : "list"

    # Order lines still to plan on the plan shown, most pressing first.
    def unplanned_order_lines
      SalesOrderLine.joins(:sales_order).merge(SalesOrder.active)
        .includes({ sales_order: :customer }, { product_spec: :line_rates })
        .select { @plan.unplanned_g(_1).positive? }
        .sort_by { [ _1.sales_order.due_on, _1.sales_order.urgent? ? 0 : 1, _1.sales_order.number, _1.id ] }
    end

    def week_param
      Date.iso8601(params[:week].to_s)
    rescue Date::Error
      Date.current
    end

    def planner_path_for(line, week_start, plan: nil, view: @view || view_param)
      planner_path(line: line.name, week: week_start.iso8601, plan:, view: (view unless view == "list"))
    end

    def render_board(status: :ok)
      load_board(@line, Schedule::Timeline.week_start_for(week_param), @plan || Schedule::Plan.current)
      render turbo_stream: [
        turbo_stream.replace("planner_board", partial: "planner/board"),
        turbo_stream.update("flash", partial: "shared/flash")
      ], status: status
    end
end
