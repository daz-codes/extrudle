# PE is now a choice of none, PE Lock or PE peelable, and antiblock has a
# percentage like anti-fog (3 Dec 2026). Specs that had PE become PE Lock;
# specs with antiblock keep it and are asked for the percentage when next edited.
class SpecPeChoiceAndAntiblockPercent < ActiveRecord::Migration[8.1]
  def up
    add_column :product_specs, :pe_choice, :string, default: "none", null: false
    execute "UPDATE product_specs SET pe_choice = 'lock' WHERE pe = 1"
    remove_column :product_specs, :pe
    rename_column :product_specs, :pe_choice, :pe
    add_check_constraint :product_specs, "pe IN ('none', 'lock', 'peelable')", name: "product_specs_pe"

    add_column :product_specs, :antiblock_bp, :integer
    add_check_constraint :product_specs, "antiblock_bp IS NULL OR (antiblock_bp > 0 AND antiblock_bp <= 10000)", name: "product_specs_antiblock_range"
  end

  def down
    remove_check_constraint :product_specs, name: "product_specs_antiblock_range"
    remove_column :product_specs, :antiblock_bp
    remove_check_constraint :product_specs, name: "product_specs_pe"
    add_column :product_specs, :pe_flag, :boolean, default: false, null: false
    execute "UPDATE product_specs SET pe_flag = 1 WHERE pe <> 'none'"
    remove_column :product_specs, :pe
    rename_column :product_specs, :pe_flag, :pe
  end
end
