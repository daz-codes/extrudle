# The floor's view of the next few days on each line (Daz, 4 Dec 2026, for the production manager).
# Operators can move a job up or down, e.g. for a quicker changeover. A swap
# that would make a job late (or later) asks first; every swap is recorded
# for the office (Floor::PlanSwap, FloorSwap).
class Floor::PlansController < ApplicationController
  include FloorOrOfficeLayout

  # The plan is the Floor page itself now.
  def show
    redirect_to floor_root_path
  end

  def move
    block = ScheduleBlock.live.find(params[:id])
    @swap = Floor::PlanSwap.new(block, params[:direction], user: Current.user)
    return render(:confirm) if @swap.made_late.any? && params[:confirm] != "1"

    @swap.save!
    redirect_to floor_root_path(anchor: helpers.dom_id(block.line, :production)),
                notice: "#{block} moved #{@swap.direction}.#{" It makes #{helpers.pluralize(@swap.made_late.size, "job")} late." if @swap.made_late.any?}"
  rescue Schedule::Error => e
    redirect_to floor_root_path, alert: e.message
  end
end
