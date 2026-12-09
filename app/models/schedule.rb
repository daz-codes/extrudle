# The production planner (PLAN.md §3). Each line has an ordered queue of
# ScheduleBlocks. Times are calculated, not typed: see Schedule::Reflow.
module Schedule
  SLOT_MINUTES = 30
  SLOT_SECONDS = SLOT_MINUTES * 60
  SLOTS_PER_DAY = 48

  class Error < StandardError; end

  module_function

  def round_up_to_slot(minutes)
    ((minutes + SLOT_MINUTES - 1) / SLOT_MINUTES) * SLOT_MINUTES
  end

  # The next 30-minute boundary at or after time. UK offsets are whole hours,
  # so UTC and Europe/London slots line up.
  def snap_up(time)
    seconds = time.to_i
    snapped = ((seconds + SLOT_SECONDS - 1) / SLOT_SECONDS) * SLOT_SECONDS
    Time.zone.at(snapped)
  end

  def on_slot?(time)
    time.to_i % SLOT_SECONDS == 0
  end

  # The earliest a job that hasn't started can be planned (Daz, 4 Dec 2026):
  # never in the past, and not more than `days_before_required` days before
  # its order's required date (config/company.yml `plan_days_before_required`,
  # 7; blank for no limit; Q110), so January's jobs don't fill this week.
  # nil for blocks that aren't held back (started jobs, maintenance…).
  def not_before(block, now: Time.current)
    return unless block.job? && !block.started?

    floor = snap_up(now)
    if (days = days_before_required) && (required = block.sales_order&.required_on)
      floor = [ floor, ProductionDay.start_of(required - days) ].max
    end
    floor
  end

  def days_before_required
    value = Company.details[:plan_days_before_required]
    value.presence && Integer(value)
  end

  # 90 => "1h 30m", 30 => "30m", 0 => "0m"
  def duration_text(minutes)
    hours, mins = minutes.divmod(60)
    [ ("#{hours}h" if hours.positive?), ("#{mins}m" if mins.positive?) ].compact.join(" ").presence || "0m"
  end

  # Minutes to make planned_g at kg_per_hour, rounded up to whole slots.
  # Integer maths only: grams × 60 ÷ (grams per hour), rounded up.
  def job_minutes(planned_g, kg_per_hour)
    grams_per_hour = kg_per_hour * Weight::GRAMS_PER_KG
    minutes = (planned_g * 60 + grams_per_hour - 1) / grams_per_hour
    [ round_up_to_slot(minutes), SLOT_MINUTES ].max
  end
end
