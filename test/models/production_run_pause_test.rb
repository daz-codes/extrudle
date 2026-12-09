require "test_helper"

class ProductionRunPauseTest < ActiveSupport::TestCase
  include ScheduleTestHelper
  include MaterialTestHelper

  setup do
    travel_to at("2026-11-16 05:00")
    @job = Schedule::Editor.new(lines(:d1)).add_job(sales_order_lines(:bf_open_700), planned_g: 1_900_000, starts_at: at(MONDAY_6AM))
    travel_to at("2026-11-16 06:10")
    start = ProductionRun::Start.new(schedule_block: @job, started_at: at(MONDAY_6AM))
    assert start.save, start.errors.full_messages.to_sentence
    @run = start.run
    @jade = bag(materials(:jade))
    load_bag(@run, @jade)
  end

  test "pausing ends the log with what's made, and the rest of the order goes back in the queue" do
    add_reels(@run, 400, 300)
    travel_to at("2026-11-16 09:00")
    pause = ProductionRun::Pause.new(run: @run, at: Time.current, reason: "Urgent order for Rhine")
    assert pause.save, pause.errors.full_messages.to_sentence

    @run.reload
    assert @run.paused?
    assert @run.ended?
    assert_match "Paused Mon 16 Nov 09:00: Urgent order for Rhine", @run.comments
    assert_equal(-700_000, @run.consumptions.sum(:quantity_g), "what the reels made came off the bag")
    assert_equal 700_000, @job.reload.planned_g, "the job shrinks to what was made"

    rest = pause.remainder
    assert_equal [ lines(:d1), 9_300_000 ], [ rest.line, rest.planned_g ], "the order line is 10,000 kg"
    assert_nil rest.production_run
    assert ProductionRun::Board.new.entries.first.run.nil?, "the line is free for another job"
  end

  test "it needs a running log with reels" do
    pause = ProductionRun::Pause.new(run: @run)
    assert_not pause.save
    assert_includes pause.errors.full_messages, "Enter the reels made so far before pausing"

    add_reels(@run, 400)
    @run.update_columns(status: "finished")
    assert_not ProductionRun::Pause.new(run: @run.reload).save
  end
end
