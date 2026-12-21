require "test_helper"

# Stu's list has no sub categories (21 Dec 2026): each category is one material.
class MaterialCategoryTest < ActiveSupport::TestCase
  test "a new category is bought and stocked as a material of the same name" do
    flake = MaterialCategory.create!(name: "rPET Flake", kind: "feedstock", position: 3)
    assert_equal "rPET Flake", flake.material.name
    assert flake.material.recycled?
    assert flake.material.purchased?
    assert flake.material.own_category?

    assert MaterialCategory.create!(name: "Virgin PET", kind: "feedstock", position: 4).material.virgin?
    assert MaterialCategory.create!(name: "Antifog", kind: "additive", position: 1).material.virgin?
  end

  test "renaming a category renames its material, which keeps its stock and orders" do
    category = MaterialCategory.create!(name: "Tray regrind", kind: "feedstock", position: 5)
    material = category.material
    category.update!(name: "Tray / Trim Regrind")
    assert_equal "Tray / Trim Regrind", material.reload.name
    assert_equal material, category.reload.material
  end

  test "a category can't take the name of a material in another category" do
    category = MaterialCategory.new(name: "jade", kind: "feedstock", position: 9)
    assert_not category.valid?
    assert_includes category.errors[:name], "is already a material in another category"
  end

  test "a category whose material already exists doesn't make a second one" do
    assert_no_difference -> { Material.count } do
      material_categories(:virgin).update!(name: "JADE")
    end
    assert_equal materials(:jade), material_categories(:virgin).reload.material
  end
end
