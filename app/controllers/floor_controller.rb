# The Floor page: each line's plan for the next few days (Daz, 4 Dec 2026, for
# the production manager), with the running job's buttons on its card, and goods in, meter
# readings and help below. Jobs can be moved up or down (Floor::PlansController).
class FloorController < ApplicationController
  layout "floor"

  def show
    @from = Time.current
    @to = @from + Floor::PlanSwap::DAYS.days
    @lines = Line.active.ordered.to_a
    # What's still to do in the window, and the job that's running even if it's over its planned time.
    @blocks = @lines.index_with do |line|
      line.schedule_blocks.ordered.where(starts_at: ...@to)
          .includes(production_run: :reels, sales_order_line: [ :product_spec, { sales_order: :customer } ]).to_a
          .select { _1.ends_at >= @from || _1.production_run&.running? }
    end
  end
end
