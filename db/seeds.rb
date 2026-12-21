# Demo data. Idempotent: safe to run more than once (bin/rails db:seed).
# All company names are fictional.
#
# Production never gets the demo users unless DEMO_SEEDS=true (the stu.daz.codes
# preview), and then their password comes from credentials (demo_password), not
# this repo. Kamal runs db:prepare, which seeds a fresh database, so otherwise
# production only gets the first admin, and only from ADMIN_EMAIL / ADMIN_PASSWORD.

demo_in_production = Rails.env.production? && ENV["DEMO_SEEDS"] == "true"

# The material categories every install needs (also on a real production
# database, so materials can be imported at go-live).
# Extruder feed stock, laminates and additives (PLAN.md §11 Q99), named as on
# the production manager's PO template (21 Dec 2026), plus Misc regrind and
# Antifog. Admins can change the list under Master data › Material categories.
STANDARD_CATEGORIES = [
  [ "Virgin Polymer", "feedstock", "Main-Ex and Co-Ex virgin resin" ],
  [ "rPET Pellet", "feedstock", "Post-consumer pellet" ],
  [ "rPET Flake", "feedstock", "Post-consumer flake" ],
  [ "Tray / Trim Regrind", "feedstock", "Chipped trays, sheet and edge trim" ],
  [ "Preform Regrind", "feedstock", "Reground preforms" ],
  [ "Misc Regrind", "feedstock", "Other regrind" ],
  [ "PE Film for Laminating", "laminate", "PE film laminated on" ],
  [ "Silicone Antiblock", "additive", "Silicone antiblock masterbatch" ],
  [ "Silicone Emulsion", "additive", "Silicone coating bath" ],
  [ "Antifog", "additive", nil ],
  [ "Other", "additive", nil ]
].freeze

def seed_categories
  STANDARD_CATEGORIES.each_with_index.to_h do |(name, kind, description), index|
    [ name, MaterialCategory.find_or_create_by!(name: name) { _1.assign_attributes(kind:, description:, position: index + 1) } ]
  end
end

if Rails.env.production? && !demo_in_production
  email, password = ENV["ADMIN_EMAIL"], ENV["ADMIN_PASSWORD"]

  if email.present? && password.present?
    User.find_or_create_by!(email_address: email) do |user|
      # The first admin can sign in from any computer, to approve the others (Slice 8a).
      user.assign_attributes(name: ENV.fetch("ADMIN_NAME", "Admin"), role: "admin", password: password, sign_in_anywhere: true)
    end
    puts "Ensured admin user #{email}"
    seed_categories
    Meter.seed_standard!
  else
    puts "Skipping seeds in production. Set ADMIN_EMAIL and ADMIN_PASSWORD to create the first admin."
  end
  return
end

DEMO_PASSWORD = if demo_in_production
  Rails.application.credentials.demo_password.presence || raise("DEMO_SEEDS needs demo_password in credentials")
else
  "extrudle-demo"
end

# On the preview, the owner signs in with his own address (credentials: demo_admin_email).
stu_email = (Rails.application.credentials.demo_admin_email.presence if demo_in_production) || "admin@extrudle.test"

[
  { name: "Sam Ashworth",  email_address: stu_email,              role: "admin", sign_in_anywhere: true },
  { name: "Jo Ashworth", email_address: "office@extrudle.test", role: "office" },
  { name: "Ed Ashworth", email_address: "floor@extrudle.test",  role: "floor" }
].each do |attrs|
  user = User.find_or_create_by!(email_address: attrs[:email_address]) do |new_user|
    new_user.assign_attributes(attrs.merge(password: DEMO_PASSWORD))
  end
  # Users created before Slice 8a (the preview's the owner) get "sign in anywhere" too.
  user.update!(sign_in_anywhere: true) if attrs[:sign_in_anywhere] && !user.sign_in_anywhere?
end

# --- Staff (no sign-in; picked on the log forms) -----------------------------
[ [ "Dave Hirst", "DH" ], [ "Sam Okafor", "SO" ], [ "Priya Mistry", "PM" ], [ "Kev Shaw", "KS" ] ].each do |name, initials|
  StaffMember.find_or_create_by!(initials:) { _1.name = name }
end

# --- Lines -------------------------------------------------------------------
# Rates and changeovers as on the owner's paper plans (16 Nov 2026): about 500 kg/h on
# D1 and 570 kg/h on D2 whatever the spec, and no time planned for changeovers
# (PLAN.md §11 Q88, Q89).
lines = [
  { name: "D1", machine_no: "1", default_changeover_minutes: 0, default_kg_per_hour: 500, position: 1 },
  { name: "D2", machine_no: "2", default_changeover_minutes: 0, default_kg_per_hour: 570, position: 2 }
].to_h { |attrs| [ attrs[:name], Line.find_or_create_by!(name: attrs[:name]) { _1.assign_attributes(attrs) } ] }

# The electricity meters read each day (Slice 15), also on a real production database.
Meter.seed_standard!

# --- Customers ---------------------------------------------------------------
customers = [
  [ "Brightform Packaging Ltd", "Hannah Cole", "GBP", "Unit 7, Brightform Park\nLeeds\nLS10 1AB" ],
  [ "Castleton Thermoforming", "Raj Patel", "GBP", "Castleton Works, Mill Lane\nSheffield\nS9 2RT" ],
  [ "Delta Blister Solutions", "Mark Ellis", "GBP", "14 Delta Way\nTelford\nTF3 3BD" ],
  [ "Fenwick Medical Trays", "Sarah Odum", "GBP", "Fenwick House, Kingsway\nGateshead\nNE11 0SX" ],
  [ "Greenway Punnets", "Tom Hirst", "GBP", "Greenway Farm Estate\nSpalding\nPE11 3YT" ],
  [ "Harbour Point Displays", "Lucy Barnes", "GBP", "3 Harbour Point\nBristol\nBS11 9FG" ],
  [ "Kestrel Food Packaging", "Ian McLeod", "GBP", "Kestrel Road\nLivingston\nEH54 5DA" ],
  [ "Lumen Cosmetics Packaging", "Amira Shah", "EUR", "ZI des Bruyères, 8 rue Lumière\n27000 Évreux\nFrance" ],
  [ "Northgate Clamshells", "Dan Price", "GBP", "Northgate Industrial Park\nWarrington\nWA2 8TX" ],
  [ "Orchard Fresh Containers", "Megan Lloyd", "GBP", "Orchard Way\nEvesham\nWR11 1BP" ],
  [ "Pennine Industrial Trays", "Chris Walsh", "GBP", "Unit 22, Pennine Business Park\nHuddersfield\nHD2 1GQ" ],
  [ "Rhine Valley Verpackung GmbH", "Jonas Weber", "EUR", "Industriestraße 12\n67059 Ludwigshafen\nGermany" ]
].to_h do |name, contact, currency, address|
  # Sage 50 style account references (BRIGHT01). EU customers use T4, the rest T1.
  sage_ref = "#{name.gsub(/[^A-Za-z]/, "").first(6).upcase}01"
  customer = Customer.find_or_create_by!(name: name) do
    _1.assign_attributes(contact_name: contact, currency: currency, address: address, sage_account_ref: sage_ref,
                         sage_tax_code: currency == "EUR" ? "T4" : "T1")
  end
  # Fill in what was added to the seeds after this customer was created (the preview keeps its data).
  missing = { address: address, sage_account_ref: sage_ref }.select { |field, _| customer[field].blank? }
  missing[:sage_tax_code] = "T4" if currency == "EUR" && missing.key?(:sage_account_ref)
  customer.update!(missing) if missing.any?
  [ name, customer ]
end

# --- Suppliers ---------------------------------------------------------------
suppliers = [
  [ "Albion Polymers", "United Kingdom", "GBP", "DAP" ],
  [ "Baltic Resin Trading", "Poland", "EUR", "FCA" ],
  [ "Circular Flake Co", "United Kingdom", "GBP", "DAP" ],
  [ "EuroCap Polymers BV", "Netherlands", "EUR", "DAP" ],
  [ "Iberia Recycling SL", "Spain", "EUR", "CPT" ],
  [ "Midlands Masterbatch", "United Kingdom", "GBP", "DAP" ],
  [ "Pacific Resin Exports", "Malaysia", "USD", "CIF" ],
  [ "Silcoat Chemicals", "United Kingdom", "GBP", "EXW" ]
].to_h do |name, country, currency, incoterm|
  [ name, Supplier.find_or_create_by!(name: name) { _1.assign_attributes(country:, currency:, incoterm:, payment_terms: "30 days end of month") } ]
end

# --- Material categories and materials ---------------------------------------
categories = seed_categories

[
  [ "JADE", "CZ-302", "Virgin Polymer", "Pacific Resin Exports", "virgin", "purchased" ],
  [ "Albion Clear", "AC-80", "Virgin Polymer", "Albion Polymers", "virgin", "purchased" ],
  [ "Baltic Virgin", "BV-76", "Virgin Polymer", "Baltic Resin Trading", "virgin", "purchased" ],
  [ "EuroCap Co-Ex", "EC-200", "Virgin Polymer", "EuroCap Polymers BV", "virgin", "purchased" ],
  [ "Clear PCW flake", "Hot-washed", "rPET Flake", "Circular Flake Co", "recycled", "purchased" ],
  [ "Iberia PCW flake", "Grade A", "rPET Flake", "Iberia Recycling SL", "recycled", "purchased" ],
  [ "Regrind chip", nil, "Tray / Trim Regrind", nil, "recycled", "internal" ],
  [ "Silicone masterbatch", "SM-10", "Silicone Antiblock", "Midlands Masterbatch", "virgin", "purchased" ],
  [ "Antifog masterbatch", "AF-2", "Antifog", "Midlands Masterbatch", "virgin", "purchased" ],
  [ "Silicone emulsion", "SE-35", "Silicone Emulsion", "Silcoat Chemicals", "virgin", "purchased" ]
].each do |name, grade, category, supplier, origin, source|
  Material.find_or_create_by!(name: name) do |material|
    material.assign_attributes(grade:, material_category: categories.fetch(category),
                               supplier: supplier && suppliers.fetch(supplier), origin:, source:)
  end
end

# --- Product specs and line rates --------------------------------------------
# [code, customer, width mm, micron, silicone, silicone %, antiblock %, PE, D1 kg/h, D2 kg/h, extras]
# A nil rate uses the line's default. KF-900-450 is wound on 500 kg rolls, which run slower on D2.
[
  [ "BF-700-250", "Brightform Packaging Ltd", 700, 250, "underside", "0.5", "0.5", "none", nil, nil, { customer_part_no: "BF-2231" } ],
  [ "BF-650-300", "Brightform Packaging Ltd", 650, 300, "underside", "0.5", "0.5", "none", nil, nil, {} ],
  [ "CT-820-400", "Castleton Thermoforming", 820, 400, "none", nil, nil, "none", nil, nil, { reels_per_pallet: 1 } ],
  [ "DB-560-200", "Delta Blister Solutions", 560, 200, "both", "0.8", "0.5", "none", nil, nil, { customer_tool_no: "T-118" } ],
  [ "FM-600-350", "Fenwick Medical Trays", 600, 350, "none", nil, nil, "lock", nil, nil, { label_inside_core: true, packaging_notes: "Best-quality pallets only." } ],
  [ "GP-750-275", "Greenway Punnets", 750, 275, "reverse", "0.4", "0.5", "none", nil, nil, {} ],
  [ "KF-900-450", "Kestrel Food Packaging", 900, 450, "none", nil, nil, "peelable", nil, 500, { core_inches: 3 } ],
  [ "LC-500-180", "Lumen Cosmetics Packaging", 500, 180, "underside", "0.6", "0.5", "none", nil, nil, { packaging_notes: "Least adhesive tape on core." } ],
  [ "OF-700-250", "Orchard Fresh Containers", 700, 250, "underside", "0.5", "0.5", "none", nil, nil, { antifog_pct: "2", packaging_notes: "Anti-fog on one side only: label which side." } ],
  [ "STK-1000-500", nil, 1000, 500, "none", nil, nil, "none", nil, nil, { reel_limit: "max_roll_on_side" } ]
].each do |code, customer, width, micron, silicone, silicone_pct, antiblock_pct, pe, d1, d2, extras|
  # The customer's short code starts its SKUs (BF-700-250).
  customers.fetch(customer).then { _1.update!(short_code: code.split("-").first) if _1.short_code.blank? } if customer
  spec = ProductSpec.find_or_create_by!(code: code, revision: 1) do |s|
    s.assign_attributes({
      customer: customer && customers.fetch(customer), width_mm: width, thickness_micron: micron,
      silicone:, silicone_pct:, antiblock: antiblock_pct.present?, antiblock_pct:, pe:, max_diameter_mm: 1000, max_reel_kg: "1100"
    }.merge(extras))
  end

  { "D1" => d1, "D2" => d2 }.each do |line_name, rate|
    next unless rate
    LineRate.find_or_create_by!(product_spec: spec, line: lines.fetch(line_name)) { _1.kg_per_hour = rate }
  end
end

# Delivery sites (orders pick one; without one they go to the customer's address).
cinderford = customers.fetch("Kestrel Food Packaging").delivery_sites
                      .find_or_create_by!(name: "Eastfield") { _1.address = "Unit 4, Forest Vale Industrial Estate\nCinderford\nGL14 2PH" }
customers.fetch("Kestrel Food Packaging").delivery_sites.find_or_create_by!(name: "Gloucester") { _1.address = "Bristol Road\nGloucester\nGL2 5YB" }

# --- Sales orders ------------------------------------------------------------
# Required dates are relative to today so the order list always has overdue,
# this-week and later orders to show.
today = Date.current
[
  # [customer PO, customer, days from today, urgent, status, [[spec code, quantity kg], ...], extras]
  [ "M15159", "Brightform Packaging Ltd", -2, true, "open", [ [ "BF-700-250", 10_000 ] ] ],
  [ "P15745", "Brightform Packaging Ltd", 3, false, "open", [ [ "BF-650-300", 6_500 ], [ "BF-700-250", 4_000 ] ] ],
  [ "CT-88213", "Castleton Thermoforming", 5, false, "open", [ [ "CT-820-400", 12_000 ] ] ],
  [ "DBS-4410", "Delta Blister Solutions", 1, true, "open", [ [ "DB-560-200", 3_200 ] ] ],
  [ "FMT-0921", "Fenwick Medical Trays", 9, false, "open", [ [ "FM-600-350", 8_000 ] ] ],
  [ "GP-7781", "Greenway Punnets", 12, false, "open", [ [ "GP-750-275", 15_000 ] ], { required_week: true } ],
  [ "KFP-3302", "Kestrel Food Packaging", 16, false, "open", [ [ "KF-900-450", 20_000 ], [ "STK-1000-500", 5_000 ] ], { delivery_site: cinderford } ],
  [ "LCP-118", "Lumen Cosmetics Packaging", 24, false, "open", [ [ "LC-500-180", 2_500 ] ] ],
  [ "OFC-5520", "Orchard Fresh Containers", 30, false, "open", [ [ "OF-700-250", 9_000 ] ] ],
  [ "PIT-207", "Pennine Industrial Trays", 7, false, "cancelled", [ [ "STK-1000-500", 4_000 ] ] ]
].each do |po, customer_name, days, urgent, status, lines, extras = {}|
  customer = customers.fetch(customer_name)
  order = SalesOrder.find_or_create_by!(customer: customer, customer_po_ref: po) do |o|
    o.required_on = today + days
    o.urgent = urgent
    o.assign_attributes(extras)
  end
  next unless order.lines.none?

  lines.each do |code, kg|
    # Prices per tonne in the customer's currency, so the Sage export has amounts.
    order.lines.create!(product_spec: ProductSpec.find_by!(code: code, revision: 1), quantity: kg.to_s,
                        price_per_tonne: (1_550 + code.sum % 300).to_s)
  end
  order.update!(status: status)
end

# --- Purchase orders -----------------------------------------------------------
# Dates are relative to today, so there's a draft, some sent POs (one overdue)
# and a cancelled one to show.
[
  # [supplier, days from today, status, supplier ref, [[material, kg, price per tonne, pallets × kg], ...]]
  [ "Pacific Resin Exports", 21, "sent", "PRE-Q-2291", [ [ "JADE", "44,000", "1,240.00", [ 40, "1,100" ] ] ] ],
  [ "EuroCap Polymers BV", -1, "sent", "OC-55102", [ [ "EuroCap Co-Ex", "11,000", "1,610.00" ] ] ],
  [ "Circular Flake Co", 6, "sent", nil, [ [ "Clear PCW flake", "20,000", "720.00" ] ] ],
  [ "Midlands Masterbatch", 9, "draft", nil, [ [ "Silicone masterbatch", "1,000", "2,950.00" ], [ "Antifog masterbatch", "250", "3,400.00" ] ] ],
  [ "Iberia Recycling SL", 14, "cancelled", "IR-0419", [ [ "Iberia PCW flake", "22,000", "690.00" ] ] ]
].each do |supplier_name, days, status, ref, lines|
  supplier = Supplier.find_by!(name: supplier_name)
  next if PurchaseOrder.exists?(supplier:)

  order = PurchaseOrder.new(supplier:, supplier_ref: ref, expected_on: today + days)
  order.save_with_number || raise(order.errors.full_messages.to_sentence)
  lines.each do |material, quantity, price, (pallets, per_pallet_kg)|
    order.lines.create!(material: Material.find_by!(name: material), quantity:, price_per_tonne: price, pallets:, per_pallet_kg:)
  end
  order.mark_sent! if status.in?(%w[ sent cancelled ])
  order.cancel! if status == "cancelled"
end

# --- Stock -------------------------------------------------------------------
# Opening stock and regrind (no PO), half a JADE delivery and part of a flake
# delivery. A few JADE bags are moved to storage and one bag is reweighed.
if Lot.none?
  Lot.transaction do
    admin = User.find_by(role: "admin")
    receive = ->(**attrs) { Stock::Receipt.new(**attrs).tap { _1.user = admin }.tap(&:save!).lots }

    receive.(material_id: Material.find_by!(name: "Albion Clear").id, quantity: "8,800", bags: 8,
             received_on: today - 30, supplier_lot_ref: "AC-2210", notes: "Opening stock")
    receive.(material_id: Material.find_by!(name: "EuroCap Co-Ex").id, quantity: "3,250", bags: 3,
             received_on: today - 30, supplier_lot_ref: "EC-7781", notes: "Opening stock")
    receive.(material_id: Material.find_by!(name: "Regrind chip").id, quantity: "2,960", bags: 4, received_on: today - 2)

    jade_line = PurchaseOrder.find_by!(supplier: Supplier.find_by!(name: "Pacific Resin Exports")).lines.sole
    jade = receive.(purchase_order_line: jade_line, quantity: "22,000", bags: 20, first_bag_no: "939",
                    supplier_lot_ref: "CZ302-26-118", delivery_ref: "DN-55120", received_on: today - 3)
    Stock::Transfer.call(jade.last(6), to: "storage", user: admin, note: "No room by the line")
    Stock::Adjustment.new(lot: jade.first, counted_kg: "1,092.5", reason: "Reweighed: torn bag").tap { _1.user = admin }.save!

    flake_line = PurchaseOrder.find_by!(supplier: Supplier.find_by!(name: "Circular Flake Co")).lines.sole
    receive.(purchase_order_line: flake_line, quantity: "9,860", bags: 10, supplier_lot_ref: "CF-0921",
             delivery_ref: "CF-DN-3312", received_on: today - 1)
  end
end

# --- Production plan ---------------------------------------------------------
# Both lines start at 06:00 today (UK time). Order lines are planned in
# required-date order, alternating lines (D1 only for specs D2 can't run);
# changeovers are added automatically.
# Nothing is locked, so dragging any block shunts the others along. D1 has an
# engineer visit in the queue after its second job.
if ScheduleBlock.none?
  start = Time.zone.parse("06:00", Date.current)
  d1, d2 = lines.fetch("D1"), lines.fetch("D2")
  editors = { d1 => Schedule::Editor.new(d1), d2 => Schedule::Editor.new(d2) }

  plannable = SalesOrderLine.joins(:sales_order).merge(SalesOrder.where(status: "open").by_required_date)
    .includes(product_spec: :line_rates).to_a
  plannable.first(8).each_with_index do |order_line, index|
    line = index.even? ? d1 : d2
    line = d1 unless order_line.product_spec.kg_per_hour_on(d2) # own rate or the line's default
    first_on_line = line.schedule_blocks.none?
    editors[line].add_job(order_line, starts_at: (start if first_on_line))
    if line == d1 && d1.schedule_blocks.jobs.count == 2
      editors[d1].add(ScheduleBlock.new(kind: "planned_maintenance", duration_minutes: 240, notes: "Engineer visit: screw inspection"))
    end
  end

  editors[d2].add(ScheduleBlock.new(kind: "no_orders", duration_minutes: 480, notes: "Nothing to run yet"))
end

# A few jobs with their own colour; the rest are lime (seeded once, so a planner's
# changes stick). Not while a plan is being drafted: publishing it would put the
# draft's colours back.
if PlanDraft.none? && ScheduleBlock.live.job.where.not(colour: nil).none?
  ScheduleBlock.live.job.order(:starts_at).to_a.values_at(1, 3, 5).compact.zip(%w[ raspberry blueberry mango ]).each do |job, colour|
    Schedule::Editor.new(job.line).update(job, colour:)
  end
end

# --- Recipes -----------------------------------------------------------------
# Recipes are set on jobs. The first BF-700-250 job has its own; the rest use
# the standard mix (PLAN.md §11 Q6). Once only, so a planner's changes stick.
if PlanDraft.none? && ScheduleBlock.live.job.where.not(recipe_bp: nil).none? &&
   (job = ScheduleBlock.live.job.joins(sales_order_line: :product_spec).where(product_specs: { code: "BF-700-250" }).order(:starts_at).first)
  shares = Recipe.new.parse("virgin_coex" => "12", "virgin_mainex" => "48", "pcw" => "30", "regrind" => "10") || raise("recipe")
  Schedule::Editor.new(job.line).update(job, recipe_bp: shares)
end

# --- Production log ----------------------------------------------------------
# D1's first job is running as despatch 731 (carrying on from the paper logs),
# with the prestart checks done and a couple of width and thickness readings.
if ProductionRun.none? && (job = ProductionRun::Board.next_job_for(lines.fetch("D1")))
  admin = User.find_by(role: "admin")
  start = ProductionRun::Start.new(schedule_block: job, despatch_number: 731, started_at: job.starts_at.past? ? job.starts_at : Time.current.change(sec: 0),
                                   technician_days: "Dave Hirst", technician_nights: "Kev Shaw", antiblock_batch_no: "AB-5-2611")
  start.user = admin
  start.save || raise(start.errors.full_messages.to_sentence)
  run = start.run
  ProductionRun::Checklist.items("prestart").each_key { run.record_check(stage: "prestart", item: _1, passed: true, user: admin) }
  spec = run.product_spec
  run.record_measurement(stage: "startup", item: "width", actual: (spec.width_mm + 1).to_s, user: admin)
  run.record_measurement(stage: "startup", item: "thickness", actual: format(".%03d", spec.thickness_micron + 4), user: admin)

  # Seven reels so far, two to a pallet, spread between the start and now.
  weights = [ "1,042.5", "1,061", "1,055.5", "1,048", "1,066.5", "1,039", "1,052" ]
  step = (Time.current - run.started_at) / (weights.size + 1)
  weights.each_with_index do |weight_kg, index|
    run.reels.create!(weight_kg:, length_m: 5_620 + index * 7, pallet_no: index / 2 + 1, initials: index < 4 ? "DH" : "KS",
                      produced_at: run.started_at + step * (index + 1), user: admin)
  end

  # The bags on its feeds: JADE bag 939 ran out at reel 5 and bag 940 went on.
  first_lot = ->(material, **where) { Lot.joins(:material).where(materials: { name: material }, location: "on_site", **where).order(:code).first! }
  [
    [ first_lot.("EuroCap Co-Ex"), "virgin_coex", 1, "DH" ],
    [ first_lot.("JADE", bag_no: "939"), "virgin_mainex", 1, "DH" ],
    [ first_lot.("Clear PCW flake"), "pcw", 1, "DH" ],
    [ first_lot.("Regrind chip"), "regrind", 3, "DH" ],
    [ first_lot.("JADE", bag_no: "940"), "virgin_mainex", 5, "KS" ]
  ].each do |lot, feed, from_reel_no, initials|
    loading = ProductionRun::LoadMaterial.new(run: run.reload, lot_code: lot.code, feed:, from_reel_no:, initials:)
    loading.user = admin
    loading.save || raise(loading.errors.full_messages.to_sentence)
    loading.load.update_columns(loaded_at: run.reels.find_by(reel_no: from_reel_no)&.produced_at&.-(10.minutes) || run.started_at)
  end
end

# --- Dispatch ----------------------------------------------------------------
# Despatch 731's first two pallets went out this morning on DN-00001, which is
# waiting for the Sage export. Pallet 3 is ready for the next load.
if DeliveryNote.none? && (run = ProductionRun.find_by(despatch_number: 731))
  admin = User.find_by(role: "admin")
  order = run.sales_order
  note = order.delivery_notes.build(delivery_address: order.customer.address, haulier: "Pennine Haulage", vehicle_reg: "YX24 KLM")
  note.save_with_number || raise(note.errors.full_messages.to_sentence)
  note.set_pallets!([ [ run.id, 1 ], [ run.id, 2 ] ])
  note.mark_dispatched!(user: admin)
end

unless Rails.env.test?
  puts "Seeded #{User.count} users (password: #{demo_in_production ? "demo_password in credentials" : DEMO_PASSWORD}), #{Line.count} lines, #{Customer.count} customers, " \
       "#{Supplier.count} suppliers, #{Material.count} materials, #{ProductSpec.count} specs, #{SalesOrder.count} orders, #{PurchaseOrder.count} POs, #{Lot.count} lots, #{ScheduleBlock.count} plan blocks, #{ActionController::Base.helpers.pluralize(ProductionRun.count, "production log")}, #{ActionController::Base.helpers.pluralize(DeliveryNote.count, "delivery note")}"
end

# --- Production history (Slice 15) -------------------------------------------
# Made-up daily output and meter readings for the year before the demo's logs,
# as if the production manager's spreadsheet had been imported (Master data › Import). Once only.
if DailyOutput.none?
  random = Random.new(2026)
  last = ProductionDay.for(Time.current) - 1
  (last - 364..last).each do |day|
    lines.each_value do |line|
      next if Reel.joins(:production_run).where(production_runs: { line_id: line.id }, produced_at: ProductionDay.range(day)).exists?

      running = random.rand(100) >= 8 # down for a changeover or maintenance now and then
      DailyOutput.create!(line:, day:, output_g: running ? random.rand(9_500..14_500) * 1_000 : 0)
    end
    next unless day >= last - 120

    Meter.where.not(name: "Total site").find_each do |meter|
      base = meter.name.include?("crystalliser") ? 1_500 : 5_900
      MeterReading.create!(meter:, day:, energy_wh: (base + random.rand(-400..400)) * 1_000)
    end
    lines_wh = MeterReading.where(day:).sum(:energy_wh)
    MeterReading.create!(meter: Meter.find_by!(name: "Total site"), day:, energy_wh: lines_wh - random.rand(0..800) * 1_000)
  end
end

# --- A busy month ---------------------------------------------------------------
# Made-up specs, orders and jobs for the customers above, so the planner has
# about a month of work on both lines (db/demo/busy_month.rb; also
# `bin/rails demo:busy_month` for a database with other customers). Once only.
require_relative "demo/busy_month"
if SalesOrder.where(notes: "Demo order").none?
  puts Demo::BusyMonth.new.call.log
end
# Jobs done earlier this week, and one running on each line (once per week).
puts Demo::DoneThisWeek.new.call.log
