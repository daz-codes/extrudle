# Categories are extruder feed stock, laminates or additives, shown as three
# lists (§11 Q99). Existing categories become feed stock; change the others on
# their edit page.
class AddKindToMaterialCategories < ActiveRecord::Migration[8.1]
  def change
    add_column :material_categories, :kind, :string, default: "feedstock", null: false
  end
end
