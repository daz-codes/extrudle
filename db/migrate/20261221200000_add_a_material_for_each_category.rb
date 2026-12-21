# Stu's list has no sub categories (Daz, 21 Dec 2026): each material category is
# bought and stocked as one material of the same name (MaterialCategory#material).
# Adds the missing ones; existing materials are left alone.
class AddAMaterialForEachCategory < ActiveRecord::Migration[8.1]
  def up
    select_rows("SELECT id, name, kind FROM material_categories").each do |id, name, kind|
      next if select_value("SELECT 1 FROM materials WHERE LOWER(name) = LOWER(#{quote(name)})")

      origin = kind == "feedstock" && !name.match?(/virgin/i) ? "recycled" : "virgin"
      execute <<~SQL
        INSERT INTO materials (name, material_category_id, origin, source, active, created_at, updated_at)
        VALUES (#{quote(name)}, #{id.to_i}, #{quote(origin)}, 'purchased', 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
      SQL
    end
  end

  def down
    # The materials may have stock and orders by now: leave them.
  end
end
