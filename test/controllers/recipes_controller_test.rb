require "test_helper"

# The recipe cards on a planner job and on a log's Materials tab (3 Dec 2026).
class RecipesControllerTest < ActionDispatch::IntegrationTest
  include ScheduleTestHelper
  include MaterialTestHelper

  RECIPE = { virgin_coex: "10", virgin_mainex: "60", pcw: "20", regrind: "10", additives: "0" }.freeze

  setup do
    travel_to at(MONDAY_6AM)
    @job = Schedule::Editor.new(lines(:d1)).add_job(sales_order_lines(:bf_open_700), planned_g: 380_000, starts_at: at(MONDAY_6AM))
  end

  test "the planner sets a job's recipe as it's typed, and can go back to the usual one" do
    sign_in_as users(:office)
    get edit_schedule_block_path(@job)
    assert_select "#recipe form[action='#{schedule_block_recipe_path(@job)}'] input[name='recipe[virgin_coex]'][value='15']"

    patch schedule_block_recipe_path(@job), params: { recipe: RECIPE }, as: :json
    assert_response :success
    assert_equal 6_000, @job.reload.recipe_bp["virgin_mainex"]

    patch schedule_block_recipe_path(@job), params: { recipe: RECIPE.merge(pcw: "25") }, as: :json
    assert_response :unprocessable_content
    assert_equal "Not saved: the shares add up to 105%, not 100%", response.parsed_body["error"]

    delete schedule_block_recipe_path(@job)
    assert_nil @job.reload.recipe_bp
  end

  test "the log starts with its job's recipe and the floor can change it until it's finished" do
    sign_in_as users(:office)
    patch schedule_block_recipe_path(@job), params: { recipe: RECIPE }, as: :json
    start = ProductionRun::Start.new(schedule_block: @job.reload)
    assert start.save, start.errors.full_messages.to_sentence
    run = start.run
    assert_equal 6_000, run.recipe_bp["virgin_mainex"]

    # Started: the job's card is read only and points at the log.
    get edit_schedule_block_path(@job)
    assert_select "#recipe form", 0
    patch schedule_block_recipe_path(@job), params: { recipe: RECIPE.merge(virgin_mainex: "70", pcw: "10") }, as: :json
    assert_response :unprocessable_content

    sign_in_as users(:floor)
    get production_run_material_loads_path(run)
    assert_select "#recipe input[name='recipe[virgin_mainex]'][value='60']"
    patch production_run_recipe_path(run), params: { recipe: RECIPE.merge(virgin_mainex: "70", pcw: "10") }, as: :json
    assert_response :success
    assert_equal 7_000, run.reload.recipe_bp["virgin_mainex"]

    run.update_columns(status: "finished")
    patch production_run_recipe_path(run), params: { recipe: RECIPE }, as: :json
    assert_response :unprocessable_content
    assert_equal 7_000, run.reload.recipe_bp["virgin_mainex"]
  end

  test "floor users can't change a job's recipe" do
    sign_in_as users(:floor)
    patch schedule_block_recipe_path(@job), params: { recipe: RECIPE }
    assert_nil @job.reload.recipe_bp
  end
end
