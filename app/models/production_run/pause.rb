# Pausing a job part way, when a more important job comes up (Daz, 4 Dec 2026,
# for the production manager). It replaces "Extruder stopped". The log ends as paused: what the
# reels made comes off the bags' stock as a finished log's does, its job on the
# plan shrinks to the weight made, and the rest of the order line goes back in
# the queue as a new job, as close to its required date as it can still finish
# by (Schedule::AutoPlan). The line is then free to start the other job.
#
#   pause = ProductionRun::Pause.new(run:, at: Time.current, reason: "Urgent order for Brightform")
#   pause.user = Current.user
#   pause.save   # => true, or false with errors
class ProductionRun::Pause
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :at, :datetime, default: -> { Time.current.change(sec: 0) }
  attribute :reason, :string

  attr_accessor :run, :user
  attr_reader :remainder

  validates :at, presence: true
  validate :run_can_pause

  def save
    return false unless valid?

    ProductionRun.transaction do
      note = [ run.comments.presence, "Paused #{I18n.l(at, format: "%a %-d %b %H:%M")}#{": #{reason.strip}" if reason.present?}" ].compact.join("\n")
      run.update!(status: "paused", ended_at: at, finished_by: user, comments: note)
      run.material_use.post!(user:)
      run.material_loads.map(&:lot).uniq.each { Stock::Reconciliation.call(_1, user:) }

      if (job = run.schedule_block)
        Schedule::Editor.new(job.line).update(job, planned_g: run.total_g)
      end
      Schedule::AutoPlan.new(run.sales_order_line, line: run.line).call
      @remainder = run.sales_order_line.schedule_blocks.where.missing(:production_run).order(:starts_at).last
    end
    true
  rescue Schedule::Error, ActiveRecord::RecordInvalid => e
    errors.add(:base, e.message)
    false
  end

  private
    def run_can_pause
      if run.nil? || !run.running?
        errors.add(:base, "Only a running log can be paused")
      elsif run.reels.none?
        errors.add(:base, "Enter the reels made so far before pausing")
      elsif at && at < run.started_at
        errors.add(:at, "can't be before the log started (#{I18n.l(run.started_at, format: "%a %-d %b %H:%M")})")
      elsif at && at > 5.minutes.from_now
        errors.add(:at, "can't be in the future")
      end
    end
end
