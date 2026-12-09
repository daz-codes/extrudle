# The recipe belongs to the job, not the spec (3 Dec 2026). The planner sets it
# on the job (schedule_blocks.recipe_bp, nil = the last one used for the spec,
# else the standard mix); a log copies its job's recipe when it starts
# (production_runs.recipe_bp) and the floor can change it until it's finished.
# Both are { feed => basis points } adding up to 10000, as JSON of integers.
#
# A spec's own recipe is copied onto its jobs not started yet and onto its logs,
# then the spec recipes go.
class MoveRecipesToJobs < ActiveRecord::Migration[8.1]
  STANDARD_BP = { "virgin_coex" => 1_500, "virgin_mainex" => 5_000, "pcw" => 2_500, "regrind" => 1_000, "additives" => 0 }.freeze

  def up
    add_column :schedule_blocks, :recipe_bp, :json
    add_column :production_runs, :recipe_bp, :json

    recipes = select_rows("SELECT product_spec_id, feed, share_bp FROM spec_ingredients")
      .group_by(&:first).transform_values { |rows| STANDARD_BP.keys.index_with(0).merge(rows.to_h { [ _2, _3 ] }) }

    select_rows("SELECT id, product_spec_id FROM production_runs").each do |id, spec_id|
      execute "UPDATE production_runs SET recipe_bp = #{quote((recipes[spec_id] || STANDARD_BP).to_json)} WHERE id = #{id.to_i}"
    end

    recipes.each do |spec_id, shares|
      execute <<~SQL
        UPDATE schedule_blocks SET recipe_bp = #{quote(shares.to_json)}
        WHERE kind = 'job'
          AND sales_order_line_id IN (SELECT id FROM sales_order_lines WHERE product_spec_id = #{spec_id.to_i})
          AND id NOT IN (SELECT schedule_block_id FROM production_runs WHERE schedule_block_id IS NOT NULL)
          AND (source_block_id IS NULL OR source_block_id NOT IN (SELECT schedule_block_id FROM production_runs WHERE schedule_block_id IS NOT NULL))
      SQL
    end

    change_column_null :production_runs, :recipe_bp, false
    drop_table :spec_ingredients
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
