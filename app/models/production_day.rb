# A production day starts when the day shift starts (Daz, 4 Dec 2026), not at
# midnight, so a night shift's reels count towards the day it started. The
# start time is config/company.yml `production_day_starts` ("06:00"; PLAN.md
# §11 Q103). Times are Europe/London, so it's right across the clock changes.
module ProductionDay
  module_function

  def starts_at_text = Company.details[:production_day_starts].presence || "06:00"

  def start_hour = starts_at_text.split(":").first.to_i
  def start_minute = starts_at_text.split(":").last.to_i

  # The production day a moment belongs to.
  def for(time)
    local = time.in_time_zone
    date = local.to_date
    local.hour * 60 + local.min < start_hour * 60 + start_minute ? date - 1 : date
  end

  # The first moment of a production day.
  def start_of(date) = Time.zone.local(date.year, date.month, date.day, start_hour, start_minute)

  # From the start of `from` to the start of the day after `to`.
  def range(from, to = from) = start_of(from)...start_of(to + 1)

  # The production day that's just finished (what meter readings are usually for).
  def last_complete = self.for(Time.current) - 1
end
