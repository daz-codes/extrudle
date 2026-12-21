class Schedule::Changeovers
  def initialize(line, plan:)
    @line = line
    @plan = plan
  end

  # Mutates the edited blocks and returns unused rows for the editor to delete.
  # An automatic changeover before each job whose spec differs from the previous
  # job in the queue, unless the planner's own changeover already sits between
  # them (§11 Q17). Existing automatic rows are reused where possible.
  def rebuild(blocks)
    spare, manual = Schedule::LineQueue.new(blocks).ordered.partition(&:automatic?)
    spare.each { blocks.delete(_1) }

    previous_job = nil
    manual_changeover = false
    manual.each do |block|
      if block.changeover?
        manual_changeover = true
      elsif block.job?
        if !manual_changeover && needs_changeover?(previous_job, block)
          changeover = spare.shift || ScheduleBlock.new(line: line, plan_draft: plan.draft, kind: "changeover", automatic: true,
                                                        duration_minutes: Schedule.round_up_to_slot(line.default_changeover_minutes))
          changeover.queue_key = block.queue_key - BigDecimal("0.25")
          blocks << changeover
        end
        previous_job = block
        manual_changeover = false
      end
    end

    spare
  end

  private
    attr_reader :line, :plan

    def needs_changeover?(first, second)
      first && first.product_spec&.id != second.product_spec&.id && line.default_changeover_minutes.positive?
    end
end
