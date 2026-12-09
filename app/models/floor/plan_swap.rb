# The floor swapping a job with the one before or after it on the live plan
# (Daz, 4 Dec 2026, for the production manager): operators can run the next few days in a better
# order, e.g. to make a quicker changeover. The swap is tried out first, and
# #made_late says which jobs it would make late (or later), so the floor is
# warned before saving. Saved swaps go on the draft too if one is open, and
# are recorded as a FloorSwap for the office.
#
#   swap = Floor::PlanSwap.new(block, :up, user:)
#   swap.made_late   # => ["SO-00062 Brightform … would finish Tue 8 Dec 14:00, 6h late"]
#   swap.save!
class Floor::PlanSwap
  DAYS = 5 # how far ahead the floor sees and can swap

  attr_reader :block, :direction, :user

  def initialize(block, direction, user: nil)
    @block = block
    @direction = direction.to_s == "up" ? "up" : "down"
    @user = user
  end

  # What the swap would make late, worked out in a transaction that's rolled back.
  def made_late
    @made_late ||= begin
      before = lateness.transform_keys(&:id)
      result = []
      ActiveRecord::Base.transaction do
        Schedule::Editor.new(line).move(block, direction.to_sym)
        after = lateness
        result = after.filter_map do |job, minutes|
          next unless minutes > before.fetch(job.id, 0)

          "#{job.sales_order.number} #{job.sales_order.customer.name} #{job.product_spec} would finish " \
            "#{I18n.l(job.ends_at, format: "%a %-d %b %H:%M")}, #{Schedule.duration_text(minutes)} late"
        end
        raise ActiveRecord::Rollback
      end
      result
    end
  end

  def save!
    late = made_late
    ScheduleBlock.transaction do
      Schedule::Editor.new(line).move(block, direction.to_sym)
      if (draft = PlanDraft.current) && (copy = draft.blocks.find_by(source_block: block))
        Schedule::Editor.new(copy.line, plan: Schedule::Plan.new(draft)).move(copy, direction.to_sym)
      end
      FloorSwap.create!(line:, schedule_block: block, user:, direction:, summary: "#{block} moved #{direction}",
                        made_late: late.join("\n").presence)
    end
  end

  def line = block.line

  private
    # { job => minutes after its order's deadline (0 if in time) } for the line's jobs as planned now.
    def lateness
      line.schedule_blocks.reload.jobs.includes(sales_order_line: [ :product_spec, { sales_order: :customer } ]).to_h do |job|
        [ job, [ ((job.ends_at - job.sales_order.deadline) / 60).ceil, 0 ].max ]
      end
    end
end
