# Keeps the plan in step with the clock (Daz, 4 Dec 2026): a job that hasn't
# started is never planned in the past (Schedule.not_before), so every half
# hour each line is reflowed, live and draft, and jobs whose time has gone by
# without starting move up to now. Edits reflow too; this covers quiet spells,
# like a weekend, so Monday's plan shows which jobs are now late.
class PlanCatchUpJob < ApplicationJob
  queue_as :default

  def perform
    plans = [ Schedule::Plan.live, (Schedule::Plan.new(PlanDraft.current) if PlanDraft.current) ].compact
    plans.each do |plan|
      Line.active.find_each { Schedule::Editor.new(_1, plan:).reflow }
    end
  end
end
