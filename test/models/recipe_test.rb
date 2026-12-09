require "test_helper"

class RecipeTest < ActiveSupport::TestCase
  include ScheduleTestHelper
  include MaterialTestHelper

  test "no shares is the standard mix" do
    recipe = Recipe.new
    assert recipe.standard?
    assert_equal Recipe::STANDARD_BP, recipe.shares_bp
    assert_equal 10_000, recipe.shares_bp.values.sum
    assert_equal "15", recipe.percent("virgin_coex")
    assert_equal "Standard mix", recipe.description
  end

  test "a spec's antiblock and anti-fog go on Additives in its standard mix, out of Virgin Main-Ex" do
    spec = ProductSpec.new(antiblock: true, antiblock_bp: 50, antifog_bp: 200)
    recipe = Recipe.standard_for(spec)
    assert recipe.standard?
    assert_equal 250, recipe.shares_bp["additives"]
    assert_equal 4_750, recipe.shares_bp["virgin_mainex"]
    assert Recipe.valid_shares?(recipe.shares_bp)
    assert_equal "Standard mix, 2.5% additives from the spec", recipe.description
  end

  test "a spec without additives, an unticked antiblock or no spec gets the plain standard mix" do
    assert_equal Recipe::STANDARD_BP, Recipe.standard_for(ProductSpec.new).shares_bp
    assert_equal Recipe::STANDARD_BP, Recipe.standard_for(ProductSpec.new(antiblock: false, antiblock_bp: 50)).shares_bp
    assert_equal Recipe::STANDARD_BP, Recipe.standard_for(nil).shares_bp
  end

  test "parses a recipe that adds up to 100%, with blanks as 0" do
    shares = Recipe.new.parse("virgin_coex" => "12.5", "virgin_mainex" => "57.5", "pcw" => "30", "regrind" => "")
    assert_equal({ "virgin_coex" => 1_250, "virgin_mainex" => 5_750, "pcw" => 3_000, "regrind" => 0, "additives" => 0 }, shares)
    assert Recipe.valid_shares?(shares)
  end

  test "rejects shares that don't add up to 100% and keeps what was typed" do
    recipe = Recipe.new
    assert_nil recipe.parse("virgin_coex" => "15", "virgin_mainex" => "50", "pcw" => "25", "regrind" => "5")
    assert_equal [ "The shares add up to 95%, not 100%" ], recipe.errors.full_messages
    assert_equal "5", recipe.percent("regrind")
  end

  test "rejects text, too many decimals and negative shares" do
    recipe = Recipe.new
    assert_nil recipe.parse("virgin_coex" => "lots", "virgin_mainex" => "50.125", "pcw" => "25", "regrind" => "10")
    assert_includes recipe.errors.full_messages, "Virgin Co-Ex is not a number"
    assert_includes recipe.errors.full_messages, "Virgin Main-Ex can have at most 2 decimal places"

    assert_nil recipe.parse("virgin_coex" => "-10", "virgin_mainex" => "110", "pcw" => "", "regrind" => "")
    assert_includes recipe.errors.full_messages, "Virgin Co-Ex must be between 0% and 100%"
  end

  test "a job uses its own recipe, else the last one a log used for the spec, else the standard mix" do
    travel_to at(MONDAY_6AM)
    editor = Schedule::Editor.new(lines(:d1))
    job = editor.add_job(sales_order_lines(:bf_open_700), planned_g: 380_000, starts_at: at(MONDAY_6AM))
    assert job.recipe.standard?

    editor.update(job, recipe_bp: Recipe.new.parse("virgin_mainex" => "90", "regrind" => "10"))
    assert_equal [ 9_000, "Set for this job" ], [ job.reload.recipe.shares_bp["virgin_mainex"], job.recipe.description ]

    # The log copies it when it starts; the next job for the spec starts from it.
    run = start_run_for(job)
    assert_equal job.recipe.shares_bp, run.recipe_bp
    run.update!(recipe_bp: Recipe.new.parse("virgin_mainex" => "80", "regrind" => "20"))

    second = editor.add_job(sales_order_lines(:bf_open_700), planned_g: 380_000)
    assert_equal [ 8_000, "Last used for BF-700-250" ], [ second.recipe.shares_bp["virgin_mainex"], second.recipe.description ]
  end

  test "a job's recipe must add up and only jobs have one" do
    travel_to at(MONDAY_6AM)
    editor = Schedule::Editor.new(lines(:d1))
    job = editor.add_job(sales_order_lines(:bf_open_700), planned_g: 380_000, starts_at: at(MONDAY_6AM))
    error = assert_raises(Schedule::Error) { editor.update(job, recipe_bp: { "virgin_mainex" => 5_000 }) }
    assert_match "adding up to 100%", error.message

    gap = editor.add(block("no_orders", 60))
    gap.recipe_bp = Recipe::STANDARD_BP
    assert_not gap.valid?
  end

  def start_run_for(job)
    start = ProductionRun::Start.new(schedule_block: job)
    assert start.save, start.errors.full_messages.to_sentence
    start.run
  end
end
