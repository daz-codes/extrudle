# Made-up work for a demo: specs, orders and planned jobs for the customers
# already in the database, so the planner looks busy for the next month.
# No customer names are written here: it uses whoever is there (Daz, 4 Dec 2026).
#
#   bin/rails demo:busy_month             # from lib/tasks/demo.rake
#   Demo::BusyMonth.new(days: 30).call    # from db/seeds.rb
#
# Orders are marked "Demo order" in their notes. Everything is random but
# repeatable (a fixed seed), and it only fills the gap: it stops once the lines
# have about `days` of work planned.
module Demo
  class BusyMonth
    THICKNESSES = [ 200, 250, 270, 300, 325, 350, 375, 390, 400, 415, 440, 450, 500, 520, 600, 675, 700, 900 ].freeze
    PACKING = [ "Best-quality pallets only.", "Least adhesive tape on the core.", "Reels flipped on the pallet, cardboard on top and strapped.",
                "Refer to the customer's packing specification sheet.", "Label which side the coating is on.", nil, nil ].freeze
    RATES = { "D1" => 538, "D2" => 506 }.freeze # kg/h, from the production manager's daily output since June 2026

    attr_reader :log

    def initialize(days: 30, seed: 2026)
      @days = days
      @random = Random.new(seed)
      @log = []
    end

    def call
      customers = Customer.active.order(:name).to_a
      lines = Line.active.ordered.to_a
      raise "Add customers and lines first" if customers.empty? || lines.empty?

      lines.each { |line| line.update!(default_kg_per_hour: RATES.fetch(line.name, 520)) if line.default_kg_per_hour.nil? }
      specs = customers.to_h { [ _1, specs_for(_1) ] }
      plans = [ Schedule::Plan.live, (Schedule::Plan.new(PlanDraft.current) if PlanDraft.current) ].compact

      # About `days` of work per line at its rate, less what's already planned from now on.
      room = lines.to_h { |line| [ line, line.default_kg_per_hour * 24 * @days * Weight::GRAMS_PER_KG - planned_g(line) ] }
      orders = 0
      ActiveRecord::Base.transaction do
        while room.values.any?(&:positive?) && orders < 150
          customer = customers[@random.rand(customers.size)]
          order = new_order(customer, specs.fetch(customer))
          orders += 1
          order.lines.reload.each do |order_line|
            line = room.max_by(&:last).first
            room[line] -= order_line.quantity_g
            plans.each { |plan| Schedule::Editor.new(line, plan:).add_job(order_line) if plan.unplanned_g(order_line).positive? }
          end
        end
      end
      @log << "#{orders} orders, about #{@days} days of work on #{lines.map(&:name).to_sentence}#{" (live plan and the draft)" if plans.size > 1}."
      self
    end

    private
      def planned_g(line)
        Schedule::Plan.live.blocks_for(line).jobs.where(ends_at: Time.current..).sum(:planned_g)
      end

      # Two to four specs per customer: their own if they have enough, else new ones.
      def specs_for(customer)
        specs = customer.product_specs.active.to_a
        (2 + @random.rand(3) - specs.size).times { specs << new_spec(customer) }
        specs
      end

      def new_spec(customer)
        width = 470 + @random.rand(63) * 5
        silicone = %w[ none none underside underside reverse both ].sample(random: @random)
        antiblock = @random.rand < 0.7
        roll_on_side = @random.rand < 0.25
        spec = ProductSpec.new(
          customer:, width_mm: width, thickness_micron: THICKNESSES.sample(random: @random),
          pe: (@random.rand < 0.12 ? %w[ lock peelable ].sample(random: @random) : "none"),
          silicone:, silicone_pct: (silicone == "none" ? nil : %w[ 0.4 0.5 0.6 0.8 ].sample(random: @random)),
          antiblock:, antiblock_pct: (antiblock ? %w[ 2 3 3.5 ].sample(random: @random) : nil),
          antifog_pct: (@random.rand < 0.08 ? "2" : nil),
          reel_limit: roll_on_side ? "max_roll_on_side" : "max_diameter", max_diameter_mm: (roll_on_side ? nil : [ 600, 800, 1000 ].sample(random: @random)),
          max_reel_kg: (@random.rand < 0.3 ? %w[ 500 750 1100 ].sample(random: @random) : nil),
          pallet_type: (@random.rand < 0.8 ? "euro" : "standard"), reels_per_pallet: [ 1, 2, 2, 2 ].sample(random: @random),
          core_orientation: (@random.rand < 0.15 ? "vertical" : "horizontal"), core_inches: (@random.rand < 0.85 ? 6 : 3),
          packaging_notes: PACKING.sample(random: @random)
        )
        spec.save!
        spec
      end

      def new_order(customer, specs)
        due = Date.current + 2 + @random.rand(@days + 5)
        week = @random.rand < 0.3
        order = SalesOrder.new(customer:, required_on: due, required_week: week, urgent: @random.rand < 0.05,
                               customer_po_ref: "P#{15_000 + @random.rand(5_000)}", notes: "Demo order")
        order.save_with_number || raise(order.errors.full_messages.to_sentence)
        specs.sample(1 + @random.rand([ 3, specs.size ].min), random: @random).each do |spec|
          kg = [ 1_000, 1_500, 2_000, 2_500, 3_000, 4_000, 5_000, 5_000, 6_000, 8_000, 15_000 ].sample(random: @random)
          order.lines.create!(product_spec: spec, quantity: kg.to_s, price_per_tonne: (1_450 + @random.rand(500)).to_s)
        end
        order
      end
  end
end

module Demo
  # Made-up work already done this week (Daz, 4 Dec 2026): on each line, jobs
  # from Monday's 06:00 up to now with finished production logs and reels,
  # and the last one still running, so the planner shows done, in progress and
  # to come. Logs are marked finished directly (no stock taken off), as the
  # demo has no bags loaded for them. Once only per line and week.
  class DoneThisWeek < BusyMonth
    def call
      monday = ProductionDay.start_of(Date.current.beginning_of_week)
      customers = Customer.active.order(:name).to_a
      return self if customers.empty?

      Line.active.ordered.each { fill(_1, monday, customers) }
      self
    end

    private
      def fill(line, monday, customers)
        done_already = ProductionRun.joins(sales_order_line: :sales_order).where(line:, started_at: monday.., sales_orders: { notes: "Demo order" }).exists?
        if done_already || ProductionRun.running.where(line:).exists?
          @log << "Line #{line.name} already has logs this week; left as it is."
          return
        end

        ActiveRecord::Base.transaction do
          editor = Schedule::Editor.new(line)
          # A little under the hours so far, so the last job is running now rather than still to start.
          kg_left = line.default_kg_per_hour.to_i * ((Time.current - monday) / 3600 * 0.85).floor
          jobs = []
          while kg_left.positive?
            customer = customers[@random.rand(customers.size)]
            order = new_order(customer, specs_for(customer))
            order.update!(required_on: Date.current + @random.rand(-2..6))
            order.lines.reload.each do |order_line|
              jobs << editor.add_job(order_line, at_end: true)
              kg_left -= order_line.quantity_g / Weight::GRAMS_PER_KG
            end
          end

          # To the front of the queue, in order, then each started (and all but
          # the last finished) so they can sit in the past from Monday 06:00.
          first_waiting = line.schedule_blocks.reload.ordered.detect { !_1.locked? && !_1.started? && !jobs.map(&:id).include?(_1.id) }
          jobs.each { editor.place(_1, before: first_waiting) }
          jobs.each_with_index do |job, index|
            start = ProductionRun::Start.new(schedule_block: job.reload, started_at: monday)
            start.save || raise(start.errors.full_messages.to_sentence)
            start.run.update_columns(status: "finished", ended_at: monday + 1.minute) unless index == jobs.size - 1
          end
          editor.start_at(monday)

          jobs.each { add_reels(_1.reload) }
          @log << "Line #{line.name}: #{jobs.size - 1} jobs done this week and one in progress."
        end
      end

      # Reels through the job's planned time (to now if it's still running), and the log's times to match.
      def add_reels(job)
        run = job.production_run
        finish = [ job.ends_at, Time.current ].min
        run.update_columns(started_at: job.starts_at, ended_at: (run.finished? ? job.ends_at : nil))
        made_g = run.finished? ? job.planned_g : (job.planned_g * (finish - job.starts_at) / (job.ends_at - job.starts_at)).to_i
        return if made_g <= 0

        count = [ (made_g / 1_000_000.0).ceil, 1 ].max
        # Written straight in: a finished log's reels can't change through the app.
        per_pallet = [ job.product_spec.reels_per_pallet.to_i, 1 ].max
        initials = StaffMember.active.first&.initials
        rows = Allocation.evenly(made_g.to_i, count).each_with_index.map do |grams, index|
          at = job.starts_at + (finish - job.starts_at) * (index + 1) / count
          { production_run_id: run.id, reel_no: index + 1, produced_at: at, weight_g: grams, pallet_no: index / per_pallet + 1,
            initials:, created_at: at, updated_at: at }
        end
        Reel.insert_all!(rows)
      end
  end
end
