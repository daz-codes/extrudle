# Shared by the job and log recipe cards, which save as they're typed
# (autosave_controller.js asks for JSON; plain form posts are redirected).
module RecipeSaving
  extend ActiveSupport::Concern

  private
    def recipe_percentages = params.fetch(:recipe, {}).permit(*Recipe::FEEDS).to_h

    def recipe_saved(path)
      respond_to do |format|
        format.json { render json: { message: "Saved" } }
        format.html { redirect_to path, notice: "Recipe saved.", status: :see_other }
      end
    end

    def recipe_not_saved(path, message)
      respond_to do |format|
        format.json { render json: { error: "Not saved: #{message.downcase_first}" }, status: :unprocessable_content }
        format.html { redirect_to path, alert: "Recipe not saved: #{message.downcase_first}.", status: :see_other }
      end
    end
end
