# The production manager's names for the material categories, from his PO
# template (21 Dec 2026), plus "Other". Renames the standard list in place, so
# materials keep their category; a name someone has already changed is left alone.
class RenameMaterialCategoriesToPoTemplate < ActiveRecord::Migration[8.1]
  RENAMES = {
    "Virgin polymer" => "Virgin Polymer",
    "PCW pellet" => "rPET Pellet",
    "PCW flake" => "rPET Flake",
    "Sheet chip regrind" => "Tray / Trim Regrind",
    "Preform regrind" => "Preform Regrind",
    "Misc regrind" => "Misc Regrind",
    "PE film" => "PE Film for Laminating",
    "Silicone masterbatch" => "Silicone Antiblock",
    "Silicone bath" => "Silicone Emulsion"
  }.freeze
  ORDER = [ "Virgin Polymer", "rPET Pellet", "rPET Flake", "Tray / Trim Regrind", "Preform Regrind", "Misc Regrind",
            "PE Film for Laminating", "Silicone Antiblock", "Silicone Emulsion", "Antifog", "Other" ].freeze

  def up
    return if select_value("SELECT COUNT(*) FROM material_categories").to_i.zero?

    RENAMES.each do |from, to|
      next if select_value("SELECT 1 FROM material_categories WHERE name = #{quote(to)} COLLATE NOCASE AND name != #{quote(from)}")

      execute "UPDATE material_categories SET name = #{quote(to)}, updated_at = CURRENT_TIMESTAMP WHERE name = #{quote(from)}"
    end
    unless select_value("SELECT 1 FROM material_categories WHERE name = 'Other' COLLATE NOCASE")
      execute "INSERT INTO material_categories (name, kind, position, created_at, updated_at) VALUES ('Other', 'additive', 0, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)"
    end
    ORDER.each_with_index do |name, index|
      execute "UPDATE material_categories SET position = #{index + 1} WHERE name = #{quote(name)} COLLATE NOCASE"
    end
  end

  def down
    RENAMES.each { |from, to| execute "UPDATE material_categories SET name = #{quote(from)} WHERE name = #{quote(to)}" }
  end

  private
    def quote(value) = connection.quote(value)
end
