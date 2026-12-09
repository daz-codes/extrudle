# The recipe card on a planner job (3 Dec 2026). Saved through Schedule::Editor
# like every other change to a job, so a draft plan carries it to publish.
# Once a log has started it has its own copy, changed on the log instead.
class JobRecipesController < ApplicationController
  include RecipeSaving
  require_role :admin, :office
  before_action :set_block

  def update
    return recipe_not_saved(edit_path, "Despatch #{@started.despatch_number} has started, so change the recipe on its log") if @started

    recipe = @block.recipe
    if (shares = recipe.parse(recipe_percentages))
      Schedule::Editor.new(@block.line, plan: @plan).update(@block, recipe_bp: shares)
      recipe_saved(edit_path)
    else
      recipe_not_saved(edit_path, recipe.errors.full_messages.to_sentence)
    end
  rescue Schedule::Error, ActiveRecord::RecordInvalid => e
    recipe_not_saved(edit_path, e.message)
  end

  # Back to the last recipe used for the spec, or the standard mix.
  def destroy
    Schedule::Editor.new(@block.line, plan: @plan).update(@block, recipe_bp: nil) unless @started
    redirect_to edit_path, notice: "This job uses #{@block.reload.recipe.description.downcase_first}.", status: :see_other
  rescue Schedule::Error => e
    redirect_to edit_path, alert: e.message, status: :see_other
  end

  private
    def set_block
      @block = ScheduleBlock.job.find(params[:schedule_block_id])
      @plan = Schedule::Plan.for(@block)
      @started = @block.started_run
      if @plan.live? && PlanDraft.current
        recipe_not_saved(edit_path, "A new plan is being drafted, so the live plan can't change. Change the recipe in the draft")
      end
    end

    def edit_path = edit_schedule_block_path(@block)
end
