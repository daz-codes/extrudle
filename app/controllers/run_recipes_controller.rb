# The recipe card on a log's Materials tab: the log copied its job's recipe
# when it started, and the floor can change it until it's finished (3 Dec 2026).
class RunRecipesController < ApplicationController
  include RecipeSaving
  include FloorOrOfficeLayout

  def update
    run = ProductionRun.find(params[:production_run_id])
    path = production_run_material_loads_path(run)
    return recipe_not_saved(path, "Despatch #{run.despatch_number} is finished, so its recipe can't change") unless run.editable?

    recipe = run.recipe
    if (shares = recipe.parse(recipe_percentages)) && run.update(recipe_bp: shares)
      recipe_saved(path)
    else
      recipe_not_saved(path, (recipe.errors.full_messages + run.errors.full_messages).to_sentence)
    end
  end
end
