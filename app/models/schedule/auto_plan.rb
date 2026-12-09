# Keeps an order line on the plan without a separate "orders to plan" step
# (Daz, 4 Dec 2026): a new line's weight goes on a line's queue (the one chosen
# on the order line form, else the line whose queue finishes first) as close
# to its required date as it can: the latest place where it still finishes by
# the order's deadline, shunting the jobs after it. If nowhere is early enough,
# it goes as early as it can (straight after the job that's running). A changed
# quantity grows or shrinks its jobs, and a deleted line's jobs come off. It works on the live plan and on a draft if one is open.
# Jobs that have started are never changed or removed.
#
#   Schedule::AutoPlan.new(order_line, line: lines(:d2)).call
#   Schedule::AutoPlan.new(order_line).unplan
class Schedule::AutoPlan
  attr_reader :order_line

  def initialize(order_line, line: nil)
    @order_line = order_line
    @line = line
  end

  # The line a new job goes on by default: the one whose live queue ends first.
  def self.suggested_line
    lines = Line.active.ordered.to_a
    lines.min_by { [ ScheduleBlock.live.where(line: _1).maximum(:ends_at) || Time.zone.at(0), lines.index(_1) ] }
  end

  def call
    return unless SalesOrder::ACTIVE_STATUSES.include?(order_line.sales_order.status)

    plans.each { sync(_1) }
  end

  # Takes the line's jobs that haven't started off every plan (before it's deleted).
  def unplan
    plans.each do |plan|
      jobs(plan).reject(&:started?).each { Schedule::Editor.new(_1.line, plan:).remove(_1) }
    end
  end

  private
    def plans = [ Schedule::Plan.live, (Schedule::Plan.new(PlanDraft.current) if PlanDraft.current) ].compact

    def jobs(plan) = plan.blocks.jobs.where(sales_order_line: order_line).order(:starts_at).to_a

    def sync(plan)
      planned = plan.planned_g(order_line)
      wanted = order_line.quantity_g.to_i
      if wanted > planned
        line = @line || jobs(plan).last&.line || self.class.suggested_line
        editor = Schedule::Editor.new(line, plan:)
        job = editor.add_job(order_line, planned_g: wanted - planned, at_end: true)
        place_by_date(editor, plan, line, job)
      elsif wanted < planned
        shrink(plan, planned - wanted)
      end
    end

    # Moves a new job (added at the back) to the latest place it still finishes
    # by its deadline: before a job not started yet, it would start when that
    # one does now. Nowhere early enough: before the first of them.
    def place_by_date(editor, plan, line, job)
      job.reload
      deadline = order_line.sales_order.deadline
      return if job.ends_at <= deadline # the back is in time

      waiting = plan.blocks_for(line).ordered.to_a.reject { _1.locked? || _1.automatic? || _1.started? || _1.id == job.id }
      return if waiting.empty?

      fits = waiting.reverse.detect { _1.starts_at + job.duration_minutes.minutes <= deadline }
      editor.place(job, before: fits || waiting.first)
    end

    # Takes the extra weight off the latest jobs not started yet.
    def shrink(plan, extra_g)
      jobs(plan).reject(&:started?).reverse_each do |job|
        break if extra_g <= 0

        editor = Schedule::Editor.new(job.line, plan:)
        if job.planned_g <= extra_g
          extra_g -= job.planned_g
          editor.remove(job)
        else
          editor.update(job, planned_g: job.planned_g - extra_g)
          extra_g = 0
        end
      end
    end
end
