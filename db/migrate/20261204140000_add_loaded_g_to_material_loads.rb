# Bags on the Materials tab are recorded by their weight when loaded, not the
# reel they started at (Daz, 4 Dec 2026, for the production manager). from_reel_no is still set,
# to the next reel, for the paper log's layout and older logs.
class AddLoadedGToMaterialLoads < ActiveRecord::Migration[8.1]
  def change
    add_column :material_loads, :loaded_g, :integer
    add_check_constraint :material_loads, "loaded_g IS NULL OR loaded_g > 0", name: "material_loads_loaded_g_positive"
  end
end
