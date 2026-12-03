# An Additives feed for antiblock, silicone and anti-fog masterbatch bags
# (PLAN.md §11 Q51).
class AddAdditivesFeed < ActiveRecord::Migration[8.1]
  OLD = "feed IN ('virgin_coex', 'virgin_mainex', 'pcw', 'regrind')"
  NEW = "feed IN ('virgin_coex', 'virgin_mainex', 'pcw', 'regrind', 'additives')"

  def up
    %i[ material_loads spec_ingredients ].each do |table|
      remove_check_constraint table, name: "#{table}_feed"
      add_check_constraint table, NEW, name: "#{table}_feed"
    end
  end

  def down
    %i[ material_loads spec_ingredients ].each do |table|
      remove_check_constraint table, name: "#{table}_feed"
      add_check_constraint table, OLD, name: "#{table}_feed"
    end
  end
end
