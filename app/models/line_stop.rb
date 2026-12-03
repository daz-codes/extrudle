# An extruder that stopped unexpectedly, e.g. a breakdown over the weekend
# (Daz, 4 Dec 2026). The floor presses "Extruder stopped" and later "Running
# again"; #restart! then puts an unplanned maintenance block of the stop's
# length on the plan, straight after the job that was running, so everything
# after it moves later and the planner shows which jobs are now late.
class LineStop < ApplicationRecord
  belongs_to :line
  belongs_to :stopped_by, class_name: "User", optional: true
  belongs_to :restarted_by, class_name: "User", optional: true
  # The unplanned maintenance block added on restart (nil if it was taken off the plan).
  belongs_to :schedule_block, optional: true

  normalizes :reason, with: ->(reason) { reason.strip.presence }

  validates :stopped_at, presence: true
  validate :stopped_in_the_past
  validate :one_open_stop_per_line, on: :create
  validate :restarted_after_stopping, if: :restarted_at

  scope :open, -> { where(restarted_at: nil) }
  scope :recent, -> { where(stopped_at: 7.days.ago..).or(open).order(stopped_at: :desc) }

  def open? = restarted_at.nil?

  def minutes = (((restarted_at || Time.current) - stopped_at) / 60).ceil

  # The stop's length as planned: whole 30-minute slots, at least one.
  def planned_minutes = [ (minutes.to_f / Schedule::SLOT_MINUTES).ceil, 1 ].max * Schedule::SLOT_MINUTES

  # Records the restart and adds the stop to the live plan (and to a draft
  # being prepared, as a copy of the live block, so publishing keeps that block
  # and this stop's link to it), in one transaction.
  def restart!(at:, user: nil)
    raise ArgumentError, "Enter when it started running again" if at.nil?

    transaction do
      update!(restarted_at: at, restarted_by: user)
      block = add_to_plan(Schedule::Plan.live)
      update!(schedule_block: block)
      add_to_plan(Schedule::Plan.new(PlanDraft.current), source: block) if PlanDraft.current
    end
  end

  def notes
    times = "#{I18n.l(stopped_at, format: "%a %-d %b %H:%M")} – #{I18n.l(restarted_at, format: restarted_at.to_date == stopped_at.to_date ? "%H:%M" : "%a %-d %b %H:%M")}"
    [ "Extruder stopped #{times}", reason ].compact.join(": ")
  end

  private
    def add_to_plan(plan, source: nil)
      block = ScheduleBlock.new(kind: "unplanned_maintenance", duration_minutes: planned_minutes, notes:, source_block: source)
      Schedule::Editor.new(line, plan:).add_stop(block, after: running_block(plan), at: stopped_at)
    end

    # The job the line was running when it stopped, in this plan: the job of the
    # log open at that moment (not one already finished), or its copy in a
    # draft. nil places the stop by time instead.
    def running_block(plan)
      live = ProductionRun.where(line:).where(started_at: ..stopped_at)
                          .where(ended_at: nil).or(ProductionRun.where(line:, started_at: ..stopped_at, ended_at: stopped_at..))
                          .order(started_at: :desc).first&.schedule_block
      return live if live.nil? || plan.live?

      plan.draft.blocks.find_by(source_block: live)
    end

    def stopped_in_the_past
      errors.add(:stopped_at, "can't be in the future") if stopped_at && stopped_at > 1.minute.from_now
    end

    def one_open_stop_per_line
      errors.add(:base, "Line #{line&.name} is already recorded as stopped") if line && LineStop.open.where(line:).exists?
    end

    def restarted_after_stopping
      errors.add(:restarted_at, "must be after it stopped (#{I18n.l(stopped_at, format: "%a %-d %b %H:%M")})") if restarted_at < stopped_at
      errors.add(:restarted_at, "can't be in the future") if restarted_at > 1.minute.from_now
    end
end
