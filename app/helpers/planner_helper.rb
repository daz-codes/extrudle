module PlannerHelper
  # Timeline colours by kind. Jobs use JobColour (their own colour or their
  # customer's); urgent ones get a black double border and late ones a red edge.
  def block_classes(block, warnings = [])
    base = case block.kind
    when "job" then JobColour.css_class(JobColour.for(block))
    when "changeover" then "bg-ink-200 text-ink-700 block-hatched"
    when "planned_maintenance" then "bg-ink-800 text-white"
    when "unplanned_maintenance" then "bg-bad-50 text-bad-800 ring-1 ring-inset ring-bad-600"
    else "bg-surface text-ink-500 ring-1 ring-inset ring-ink-300 block-hatched"
    end
    late = warnings.any? { _1.code == :late } ? "timeline-late" : nil
    [ base, urgent_border(block), late ].compact.join(" ")
  end

  # Data for a timeline bar that can be dragged to a new time (Slice 10), or
  # none: not on a read-only plan, automatic changeovers (they follow their
  # jobs), started jobs, or jobs for orders whose plan can't change.
  def drag_data(block)
    return {} unless draggable_block?(block)

    { planner_drag_target: "bar", drop_url: drop_schedule_block_path(block), block_id: block.id, starts_at: block.starts_at.iso8601,
      minutes: block.duration_minutes, locked: block.locked?, action: "pointerdown->planner-drag#press" }
  end

  # The queue in order (unlocked blocks, automatic changeovers aside), so a
  # drag on the timeline can show which two blocks a drop goes between. The
  # server works the place out the same way (Schedule::Editor#move_to_time).
  def drag_queue(blocks)
    return [] if @read_only

    blocks.reject { _1.locked? || _1.automatic? }.map do |block|
      { id: block.id, label: block.to_s, startsAt: block.starts_at.iso8601, minutes: block.duration_minutes,
        stuck: stuck_reason(block) }.compact
    end
  end

  # Why nothing can be moved past this block (Schedule::Editor#ensure_can_pass!), or nil.
  def stuck_reason(block)
    return unless block.job?
    return "has started" if block.started?

    "is #{block.sales_order.status.humanize.downcase}" unless SalesOrder::ACTIVE_STATUSES.include?(block.sales_order.status)
  end

  def draggable_block?(block)
    return false if @read_only || block.automatic? || block.started?

    !block.job? || SalesOrder::ACTIVE_STATUSES.include?(block.sales_order.status)
  end

  # Urgent jobs get a black double border, whatever their colour (Q73).
  def urgent_border(block)
    "timeline-urgent" if block.job? && block.sales_order&.urgent?
  end

  # Tappable colour swatches for a form field, one per JobColour, in a grid of
  # equal-width options: 3 x 4 (two columns on a phone).
  #
  #   colour_picker("customer[colour]", customer.colour)
  # none: offers "No colour" first (value "", stored as nil).
  def colour_picker(field_name, selected, legend: "Planner colour", hint: nil, none: false)
    choice = ->(value, swatch, text) do
      tag.label(class: "choice w-full") do
        radio_button_tag(field_name, value, selected.to_s == value, id: nil, class: "size-5 accent-ink-900") +
          tag.span(class: "colour-swatch #{swatch ? JobColour.css_class(swatch) : "bg-surface"}") + tag.span(text)
      end
    end
    tag.fieldset do
      tag.legend(legend, class: "field-label") +
        tag.div(class: "grid max-w-xl grid-cols-2 gap-2 sm:grid-cols-3") do
          safe_join((none ? [ choice.("", nil, "No colour") ] : []) + JobColour::NAMES.map { choice.(_1, _1, JobColour.label(_1)) })
        end +
        (hint ? tag.p(hint, class: "field-hint") : "".html_safe)
    end
  end

  def block_title(block)
    if block.job?
      "#{block.sales_order.number} · #{block.product_spec}"
    else
      block.kind.humanize
    end
  end

  def block_subtitle(block)
    if block.job?
      "#{block.sales_order.customer.name} · #{kg(block.planned_g)}"
    else
      block.notes.presence || (block.automatic? ? "Automatic, between specs" : nil)
    end
  end

  def duration_text(minutes) = Schedule.duration_text(minutes)

  # Hours as the paper plan writes them: "10", "10½" (durations are whole 30-minute slots).
  def print_hours(minutes)
    hours, rest = minutes.divmod(60)
    half = rest >= 30 ? "½" : ""
    hours.zero? && half.present? ? half : "#{hours}#{half}"
  end

  # How a job card in the Plan view looks (Daz, 4 Dec 2026): "done" (finished,
  # or a block whose time has passed) and "paused" (the rest went back in the queue) are faded, "running" has a green outline,
  # "late" a red one, otherwise "planned".
  def plan_card_state(block, late: false)
    run = block.started_run if block.job?
    if run&.paused?
      "paused"
    elsif run&.finished? || (run.nil? && block.ends_at <= Time.current && !block.job?)
      "done"
    elsif run
      "running"
    elsif late
      "late"
    else
      "planned"
    end
  end

  # The pill on the bottom right of a card: Done, Paused, or the required date (red when late).
  def plan_status_pill(block, state)
    case state
    when "done" then tag.span(safe_join([ check_mark("Done", class: "size-4"), "Done" ]), class: "plan-tag ml-auto")
    when "paused" then tag.span("Paused · rest back in the queue", class: "plan-tag ml-auto")
    else
      return unless block.job?

      late = state == "late"
      tag.span("Required #{required_on_text(block.sales_order, format: "%-d/%m/%y")}#{" · LATE" if late}", class: "plan-tag ml-auto #{"plan-tag-late" if late}")
    end
  end

  # The colour down the left of a job card: the job's own colour, or nil for none (the default).
  def plan_card_colour(block)
    name = block.colour or return
    { "lime" => "lime-400", "lemon" => "lemon-400" }.fetch(name, name)
  end

  # Reel size as on the production manager's plan: "800mm Dia rolls", "Max roll on side", with any weight limit.
  def plan_reel_size_text(spec)
    size = spec.max_roll_on_side? ? "Max roll on side" : ("#{spec.max_diameter_mm}mm Dia rolls" if spec.max_diameter_mm)
    [ size, ("#{kg(spec.max_reel_g)} max" if spec.max_reel_g) ].compact.join(", ").presence
  end

    def plan_time(time)
    l(time, format: "%a %-d %b %H:%M")
  end

  # The end time, with the day only when it's not the start day.
  def plan_finish(block)
    block.starts_at.to_date == block.ends_at.to_date ? l(block.ends_at, format: "%H:%M") : plan_time(block.ends_at)
  end

  def plan_range(block)
    "#{plan_time(block.starts_at)} – #{plan_finish(block)}"
  end

  def hours_value(minutes)
    DecimalInput.from_scaled_integer(minutes, 60)
  end

  def datetime_local_value(time)
    time&.strftime("%Y-%m-%dT%H:%M")
  end

  def lock_icon
    tag.svg(viewBox: "0 0 16 16", class: "inline size-3.5 shrink-0", aria: { hidden: true }, fill: "currentColor") do
      tag.path(d: "M5 7V5a3 3 0 1 1 6 0v2h.5A1.5 1.5 0 0 1 13 8.5v5a1.5 1.5 0 0 1-1.5 1.5h-7A1.5 1.5 0 0 1 3 13.5v-5A1.5 1.5 0 0 1 4.5 7H5Zm1.5 0h3V5a1.5 1.5 0 1 0-3 0v2Z")
    end
  end

  # Default start for the first block on an empty line: the next 06:00.
  def default_queue_start
    six = Time.zone.parse("06:00")
    six > Time.current ? six : six + 1.day
  end
end
