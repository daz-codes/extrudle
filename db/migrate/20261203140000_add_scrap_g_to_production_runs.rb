# Trim and scrap weighed at the end of a run (PLAN.md §11 Q46): it comes off the
# bags' stock with the reels. Nil until it's weighed.
class AddScrapGToProductionRuns < ActiveRecord::Migration[8.1]
  def change
    add_column :production_runs, :scrap_g, :integer
    add_check_constraint :production_runs, "scrap_g IS NULL OR scrap_g >= 0", name: "production_runs_scrap_g_not_negative"
  end
end
