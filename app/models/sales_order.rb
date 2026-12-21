class SalesOrder < ApplicationRecord
  include SequentialNumber
  numbered_with "SO" # Working assumption, see PLAN.md §11 Q11.

  belongs_to :customer
  belongs_to :delivery_site, optional: true
  has_many :lines, -> { order(:id) }, class_name: "SalesOrderLine", inverse_of: :sales_order, dependent: :destroy
  has_many :delivery_notes, -> { order(:created_at, :id) }, dependent: :restrict_with_error

  # scheduled, in_production, dispatched and invoiced are set by later slices
  # (planner, production log, dispatch). Slice 2 only cancels and reopens.
  enum :status, {
    open: "open", scheduled: "scheduled", in_production: "in_production",
    dispatched: "dispatched", invoiced: "invoiced", cancelled: "cancelled"
  }, default: :open, validate: true

  ACTIVE_STATUSES = %w[ open scheduled in_production ].freeze
  EDITABLE_STATUSES = %w[ open scheduled ].freeze

  normalizes :customer_po_ref, with: ->(ref) { ref.strip.upcase.presence }

  # A week order ("Required w/c 30/11/26") is stored as that week's Monday (§11 Q90).
  before_validation { self.required_on = required_on.beginning_of_week if required_week? && required_on }

  # Days after a week order's Monday that it can still go: Monday to Friday (§11 Q90).
  WEEK_DAYS_ALLOWED = 4

  validates :required_on, presence: true
  validate :customer_is_active, if: -> { new_record? || will_save_change_to_customer_id? }
  validate :customer_fixed_once_lines_exist, on: :update
  validate :delivery_site_is_the_customers

  scope :active, -> { where(status: ACTIVE_STATUSES) }
  scope :by_required_date, -> { order(required_on: :asc, urgent: :desc, number: :asc) }
  scope :search, ->(q) {
    next all if q.blank?
    like = "%#{sanitize_sql_like(q)}%"
    left_joins(:customer).where("sales_orders.number LIKE :q OR sales_orders.customer_po_ref LIKE :q OR customers.name LIKE :q", q: like)
  }

  # Date windows for the order list, relative to today (Europe/London).
  WINDOWS = {
    "overdue" => "Overdue",
    "this_week" => "This week",
    "next_two_weeks" => "Next 2 weeks",
    "later" => "Later"
  }.freeze

  # Past their last allowed day: the required day, or a week order's Friday.
  scope :overdue_on, ->(today) {
    where(required_week: false, required_on: ...today).or(where(required_week: true, required_on: ...(today - WEEK_DAYS_ALLOWED)))
  }

  scope :in_window, ->(window, today: Date.current) {
    case window
    when "overdue" then overdue_on(today).where(status: ACTIVE_STATUSES)
    when "this_week" then where(required_on: today..today.end_of_week)
    when "next_two_weeks" then where(required_on: (today.end_of_week + 1)..(today.end_of_week + 14))
    when "later" then where(required_on: (today.end_of_week + 15)..)
    else all
    end
  }

  # Order counts per date window, in one query. Overdue only counts orders still to make.
  def self.window_counts(today: Date.current)
    eow = today.end_of_week
    binds = { today:, week_cut: today - WEEK_DAYS_ALLOWED, eow:, next_start: eow + 1, next_end: eow + 14, later: eow + 15, active: ACTIVE_STATUSES }
    conditions = [
      "(sales_orders.required_on < (CASE WHEN sales_orders.required_week THEN :week_cut ELSE :today END)) AND sales_orders.status IN (:active)",
      "sales_orders.required_on BETWEEN :today AND :eow",
      "sales_orders.required_on BETWEEN :next_start AND :next_end",
      "sales_orders.required_on >= :later"
    ]
    sums = conditions.map do |condition|
      Arel.sql(sanitize_sql_array([ "COALESCE(SUM(CASE WHEN #{condition} THEN 1 ELSE 0 END), 0)", binds ]))
    end

    WINDOWS.keys.zip(unscope(:includes, :order).pick(*sums)).to_h
  end

  def total_g
    lines.sum(&:quantity_g)
  end

  def editable?
    EDITABLE_STATUSES.include?(status)
  end

  # The last day it can go: the required day, or the Friday of a week order (§11 Q90).
  def due_on
    required_week? ? required_on + WEEK_DAYS_ALLOWED : required_on
  end

  # A job is late if it finishes after this: the end of the due day, UK time (§11 Q16, Q90).
  def deadline
    (due_on + 1).in_time_zone
  end

  def late?(today: Date.current)
    required_on.present? && due_on < today && ACTIVE_STATUSES.include?(status)
  end

  # Cancelling takes the order's jobs off the planner too.
  def cancel!
    raise ArgumentError, "only open or scheduled orders can be cancelled" unless editable?

    transaction do
      Schedule::Editor.unschedule(self)
      reload.cancelled!
    end
  end

  # Moves between open and scheduled as the planner covers (or stops covering)
  # every line. Later statuses are left alone.
  def refresh_schedule_status!
    return unless editable?

    order_lines = lines.reload
    planned = ScheduleBlock.live.jobs.where(sales_order_line_id: order_lines.map(&:id)).group(:sales_order_line_id).sum(:planned_g)
    fully_planned = order_lines.any? && order_lines.all? { planned.fetch(_1.id, 0) >= _1.quantity_g }
    update!(status: fully_planned ? "scheduled" : "open") if scheduled? != fully_planned
  end

  # Finished pallets from this order's production logs that aren't on a delivery note yet.
  def pallets_to_dispatch
    ProductionRun.where(sales_order_line_id: lines.map(&:id))
      .includes(:reels, :product_spec, :delivery_note_pallets, sales_order_line: :product_spec).order(:despatch_number)
      .flat_map(&:pallets).select { _1.complete? && !_1.run.pallet_on_delivery_note?(_1.pallet_no) }
  end

  # Orders with pallets waiting to go, most pressing first.
  def self.ready_to_dispatch
    where(status: %w[ in_production dispatched ]).includes(:customer, :lines).by_required_date
      .filter_map { |order| (pallets = order.pallets_to_dispatch).any? ? [ order, pallets ] : nil }
  end

  # Weight gone out on dispatched delivery notes, per order line id.
  def dispatched_g_by_line
    Reel.joins(<<~SQL.squish).where(production_runs: { sales_order_line_id: lines.map(&:id) }).group("production_runs.sales_order_line_id").sum(:weight_g)
      JOIN production_runs ON production_runs.id = reels.production_run_id
      JOIN delivery_note_pallets ON delivery_note_pallets.production_run_id = reels.production_run_id
        AND delivery_note_pallets.pallet_no = reels.pallet_no
      JOIN delivery_notes ON delivery_notes.id = delivery_note_pallets.delivery_note_id AND delivery_notes.status = 'dispatched'
    SQL
  end

  # In production until every order line has gone out in full, then dispatched.
  # Working assumption, see PLAN.md §11 Q13 and Q66: no tolerance, so a short
  # delivery is closed by hand with mark_dispatched!.
  def refresh_dispatch_status!
    return unless in_production? || dispatched?

    dispatched = dispatched_g_by_line
    complete = lines.reload.any? && lines.all? { dispatched.fetch(_1.id, 0) >= _1.quantity_g }
    if complete && in_production?
      dispatched!
    elsif !complete && dispatched?
      in_production! # a delivery was undone; close it by hand again if it went out short
    end
  end

  # Closes an order that's gone out short (or over) by hand.
  def mark_dispatched!
    with_lock do
      raise ArgumentError, "Only orders in production can be marked dispatched" unless in_production?
      raise ArgumentError, "Dispatch at least one delivery note first" unless delivery_notes.dispatched.exists?

      dispatched!
      refresh_invoice_status!
    end
  end

  # Invoiced once it's dispatched and every dispatched delivery note has gone
  # to Sage. A draft note left behind (never sent) doesn't hold it up.
  def refresh_invoice_status!
    return unless dispatched?

    sent = delivery_notes.reload.select(&:dispatched?)
    invoiced! if sent.any? && sent.all?(&:exported?)
  end

  def reopen!
    raise ArgumentError, "only cancelled orders can be reopened" unless cancelled?
    open!
  end

  def to_s = number

  private
    def delivery_site_is_the_customers
      return if delivery_site.nil? || delivery_site.customer_id == customer_id

      errors.add(:delivery_site, "isn't one of #{customer&.name || "the customer"}'s sites")
    end

    def customer_is_active
      errors.add(:customer, "is inactive") if customer && !customer.active?
    end

    def customer_fixed_once_lines_exist
      errors.add(:customer, "can't change once the order has lines") if customer_id_changed? && lines.exists?
    end
end
