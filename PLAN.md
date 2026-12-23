# Build plan — Extrudle (Rails 8)

This file lives at the app root as `PLAN.md` (next to `CLAUDE.md`). Each **slice** is sized for one Claude Code session.
Tick boxes as you go.

---

## 1. Feasibility in short
Yes, this is very achievable. It is a classic small-manufacturing app: master data, a scheduler,
lot-tracked stock and paperwork. The only fiddly parts are:

1. **The planner UI** (drag/re-order blocks, auto-reflow of later jobs). Keep it simple: an ordered list per line that calculates times, plus a visual timeline. Drag-and-drop comes later.
2. **The shared capping polymer** — allocation between two lines (approach below).
3. **Sage** — which Sage matters (Sage 50 desktop vs Sage Business Cloud Accounting). Start with a CSV export; API later.

Scanners are easy to add later: USB/Bluetooth barcode scanners act as a keyboard, so a scan
is just text typed into a focused field. Design for that now and nothing needs rewriting.

### Storage decisions (SQLite)
- The database is **SQLite** (the Rails 8 default). The load is tiny: 5–20 users and two lines logging reels. The app, Solid Queue, Solid Cache and Solid Cable each get their own SQLite file in WAL mode.
- SQLite has no true decimal type, and `SUM()` runs in floating point. So **every quantity is an integer in its smallest unit**:
  - weights are **integer grams** (`*_g`). This is the same precision as decimal(12,3) kg, and every sum is exact.
  - money is **integer minor units** (`*_cents`, i.e. pence/cents) plus a currency string.
  - percentages are **integer basis points** (`*_bp`, so 10000 = 100%).
- Forms accept kg or tonnes. Input is parsed with BigDecimal (never Float), converted to grams, and shown as kg/t through a small `Weight` helper.
- Backups: Litestream streams the database continuously to Cloudflare R2, which gives point-in-time restore.

---

## 2. Core data model

```
Customer ─< SalesOrder ─< SalesOrderLine >─ ProductSpec
                                  │
                                  └─< ScheduleBlock (kind: job) >─ Line
Line ─< ScheduleBlock (kind: job | changeover | planned_maintenance | unplanned_maintenance | no_orders)

ProductSpec ─< SpecIngredient >─ Material        (recipe: share per layer, in basis points)
ProductSpec ─< LineRate >─ Line                   (kg/hour on that line)

Supplier ─< PurchaseOrder ─< PurchaseOrderLine >─ Material
PurchaseOrderLine ─< Lot ─< StockMovement
Material >─ MaterialCategory   (~5: virgin PE, recycled PE, capping polymer, additive/masterbatch, silicone…)

ScheduleBlock(job) ─< ProductionRun ─< RunConsumption >─ Lot
ProductionRun ─< FinishedReel >─ Pallet ─< DeliveryNoteLine >─ DeliveryNote >─ SalesOrder
```

### Key tables (MVP columns)
Field names below come from the current paperwork: form 5.4.1.1 Extrusion Production Plan and form 5.4.1.2 Production Log.

- **Line**: name (e.g. `D1`), machine_no, default_changeover_minutes
- **ProductSpec**: code, customer (optional), width_mm, thickness_micron (integer; the plan writes 250µm as ".250"), material_type (clear/laminated), pe (bool), silicone (none/underside/reverse/both), silicone_bp, antiblock (bool), core_inches (3/6), core_orientation (horizontal/vertical), reel_size (max_roll_on_side / max_diameter_mm, e.g. 600 or 1000), max_reel_g, pallet_type (euro/standard), reels_per_pallet, label_inside_core (bool), packaging_notes (text, e.g. "best-quality pallets", "least adhesive tape on core"), customer_part_no, customer_tool_no, customer_product_code, customer_description, revision, active
- **LineRate**: line, product_spec, kg_per_hour (integer)  ← drives block duration (the sample log is ~190 kg/h for 700mm × 250µm, but confirm)
- **SalesOrder**: customer, customer_po_ref (e.g. `M15159`, `P15745`), required_date, urgent (bool, e.g. "URGENT 19/08 dispatch"), status (open/scheduled/in_production/dispatched/invoiced)
- **SalesOrderLine**: product_spec, quantity_g, customer_batch_no (some customers send one, e.g. a trays customer)
- **ScheduleBlock**: line, kind, position, starts_at, ends_at, sales_order_line (nullable), planned_g, notes, locked (bool)
- **Supplier**: name, country, default_currency, default_incoterm
- **Material**: name, category, supplier (optional), grade, virgin/recycled
- **PurchaseOrder**: supplier, number, currency, incoterm (EXW/FOB/CIF/DAP/DDP…), status, expected_date
- **PurchaseOrderLine**: material, quantity_g, price_per_tonne_cents
- **Lot**: material, po_line, supplier_lot_ref, code (our QR/label ID), location, received_on, initial_g
- **StockMovement**: lot, kind, quantity_g (+/-), production_run (nullable), user, note
- **ProductionRun** (= one Production Log, identified by its **despatch number**, e.g. 731): schedule_block, line, despatch_number, started_at, ended_at, antiblock_batch_no, silicone_batch_no, pe_film_batch_no, technician_days, technician_nights, special_instructions, comments_corrective_actions, total_g
- **MaterialLoad**: production_run, feed (`virgin_coex` / `virgin_mainex` / `pcw` / `regrind`), lot, from_reel_no, to_reel_no, operator, loaded_at. *The log records materials by **reel range**, not by time, e.g. "JADE bag 939, reels 1–5".*
- **Reel** (finished): production_run, reel_no, produced_at, weight_g, length_m, pallet, spec_check_initials. The running total is calculated, not stored.
- **Pallet**: production_run, pallet_no, weight_g (often one reel per pallet)
- **RunCheck**: production_run, stage (`prestart` / `startup` / `pallet` / `end_of_run` / `line_clearance`), item, target, actual, passed (Y/N), user, at. Prestart: previous documents and labels removed, previous product cleared from the line. End: width and thickness target vs actual. Clearance: materials cleared, log and documents removed, line cleared for the new micron.
- **RunConsumption**: production_run, lot, quantity_g, method (scanned/manual/allocated). Derived from MaterialLoads (see §4).
- **DeliveryNote**: sales_order, production_run(s), number, dispatched_on, haulier, exported_to_accounts_at. A run can have up to 3 deliveries ("Nº of deliveries" box on the log).
- **Regrind** is made in-house: edge trim and scrap get reground into lots with our own lot codes (e.g. "chip"). Treat it as a Material with `source: internal`.

---

## 3. Planner logic
- **Today's plan is a sequenced list per machine with no times** (6 pages for D1). The app should feel the same: an ordered queue per line, with calculated start/finish times added.
- The **printed view should copy the current form 5.4.1.1 columns**: Customer & Order No (with part/tool/product codes and required date), Quantity, Micron, Width, PE, Silicone, Antiblock, Reel Size, Additional Info & Packaging. Operators will trust it more if it looks familiar.
- Highlight urgent orders and orders that are late against their required date (on paper this is done with coloured highlighter).
- Each line has an ordered list of blocks. Times are **calculated**, not typed:
  `job duration = planned_g ÷ (LineRate.kg_per_hour × 1000)`, rounded **up** to 30 minutes (integer maths).
- After each job the planner suggests a changeover block (line default; later: a spec-to-spec changeover matrix).
- Maintenance and "no orders" blocks have a fixed duration.
- **Reflow**: when a block is inserted, moved, resized or deleted, all later unlocked blocks on that line shift. A `locked` block (e.g. booked engineer visit) never moves; reflow flows jobs around it.
- Warnings: job finishes after the order's required date; spec has no rate for that line.
- Views: (a) week timeline per line with 30-min grid (CSS grid, 48 columns per day), (b) a printable list that replaces the Word doc.

## 4. Material consumption and the shared capping polymer
The log already records material in four streams: **Virgin Co‑Ex** (probably the capping layer), **Virgin Main‑Ex**, **PCW** (flake) and **Regrind**. Each entry names a bag (supplier, batch, bag no., ~1,000–1,100 kg) and the reel range it fed. Bags span several reels and several runs, so we can't record exact kg per run. Instead:

1. **Load**: an operator records a bag going on a feed (`MaterialLoad`) together with the first reel number. That bag moves to the line's WIP/drier location.
2. **Allocate**: when the run ends, work out each stream's kg as run output × that stream's recipe % for the spec, split across the bags loaded on it in proportion to reel weights. This gives `RunConsumption` rows with method `allocated`. All of this is integer grams: hand out the rounding remainder with the largest-remainder method so the allocated rows add up exactly to the stream total.
3. **Shared Co‑Ex polymer**: it works the same way. One bag can show up in loads on both lines, so it is allocated to whichever runs used it, across both lines.
4. **Reconcile**: when a bag is marked empty, compare its received weight with the total allocated. Post the difference as an adjustment and show it on a variance report.

The result is full traceability from any reel to its supplier bags (and back), with no weighing beyond what happens today.

## 5. Hardware notes (Phase 2)
- **Touch screens**: any tablet/all-in-one running a browser in kiosk mode, pointed at `/floor`. Install as a PWA.
- **Scanners**: USB/Bluetooth HID 2D scanners (QR needs 2D). Rugged models for the plant.
- **Label printers**: Zebra (or similar) thermal printers on the network, printing ZPL sent from the server. Use 100×150mm labels for bags and pallets.
- **QR content**: just the lot code (e.g. `L-2026-000123`), not all the data. The app looks up the rest. Keeps codes short and labels reprintable.

---

## 6. MVP — Phase 1 (no scanners)
Goal: replace the Word production plan and give a live stock figure.

- [x] **Slice 0 – Setup**: `rails new --database=sqlite3 --css=tailwind`, auth generator, Tailwind theme tokens and layout with nav (see CLAUDE.md §Design), `Weight`/`Money` display helpers, roles (admin/office/floor), Kamal config with a persistent volume for `storage/`, CI running tests. Move `PLAN.md` and `CLAUDE.md` into the app root.
- [x] **Slice 1 – Master data**: Customers, Suppliers, MaterialCategories, Materials, Lines, ProductSpecs (with dropdowns for silicone/core/etc.), LineRates. CRUD screens + seeds. Spec "duplicate as new" button.
  - Deferred: `SpecIngredient` recipes (built in Slice 7c, per feed, with a guessed standard recipe, §11 Q6) and locking used specs into new revisions (Slice 2, once orders reference specs).
- [x] **Slice 2 – Sales orders**: orders with lines (spec dropdown pre-fills spec details read-only, quantity in kg/tonnes toggle), status, list filtered by required date.
  - Also: spec revision locking (edits to a spec on an order create the next revision). Statuses after `open` are only reachable by cancel/reopen until Slices 3–8 set them. Working assumptions Q11–Q14 are in §11.
- [x] **Slice 3 – Planner model**: `ScheduleBlock`, duration calc, `Schedule::Reflow` service, locked blocks, warnings. Heavy unit tests here.
  - Built as `ScheduleBlock`, `Schedule::Reflow`, `Schedule::Editor` (add/insert/move/resize/replan/lock/unlock/remove/start_at, automatic changeovers) and `Schedule::Warnings` (late, no rate, over-planned, idle before a locked block). Orders switch between open and scheduled automatically. Assumptions: §11 Q15–Q17.
- [x] **Slice 4 – Planner UI**: per-line week timeline (48 slots/day), add job from an unscheduled order line, add changeover/maintenance/no-orders blocks, move up/down buttons (Turbo Streams), print view.
  - `/planner`: a tab per line, week navigation, and a day × 48-slot CSS grid timeline (46/50 slots on clock-change days) with a now line. A queue list with ▲ ▼ / edit / remove (Turbo Streams), "Orders to plan" (most pressing first, estimated time on this line), and "Add a block" (kind, hours, position, optional fixed time). A block edit page covers weight, hours, lock and notes. `/planner/print` is laid out like form 5.4.1.1, landscape A4, with start/finish times and urgent/late rows marked. Drag-and-drop is still Phase 3.
- [x] **Slice 5 – Purchasing**: POs with currency, incoterms, lines in kg, price/tonne; PO PDF; status (draft/sent/part-received/received).
  - Also: draft → sent → back to draft to amend, cancel/reopen. `part_received`/`received` are set by goods in (Slice 6). Our company details for the PDF are placeholders in `config/company.yml`. Working assumptions Q18–Q24 are in §11.
- [x] **Slice 6 – Goods in & stock**: receive against a PO line → creates Lots + StockMovements; set location (on site/storage/at supplier/in transit); transfer between locations; stock-on-hand by material and category; printable lot labels (A4 sheet of QR codes is fine for MVP).
  - Also: goods in splits a delivery's total weight evenly across its bags (largest remainder), stock without a PO for opening stock and regrind, weight adjustments with a reason, "close short" for part-received POs, and stock still on order. Working assumptions Q25–Q32 are in §11.
- [x] **Slice 7a – Production log (header and checks)**: start a run from a schedule block. It gets a despatch number and pre-fills customer, order, spec, gauge, width and material type. Record additive batch nos, technicians and prestart checks. Width/thickness target vs actual is shown red/green.
  - Also: the log works for floor users in the floor layout, and the floor page shows each line's running log or next job. The home page cards link to their sections. Working assumptions Q33–Q39 are in §11.
- [x] **Slice 7b – Reel entry**: a fast touch-friendly grid replacing page 2 of the log, with reel no, time (auto), weight, length, pallet and initials. Show a running total and a "% of order" bar. End-of-run checks and line clearance follow.
  - Also: the log is split into Log / Reels / End of run tabs; reels are added with Turbo and the weight box refocuses; pallet and initials carry over; finishing needs reels, both end readings, full line clearance and a comment if an end reading is out of tolerance. Working assumptions Q40–Q44 are in §11.
- [x] **Slice 7c – Material loads and allocation**: record bags per feed against reel ranges, using a lot-code field that a scanner can fill later. Allocation and reconciliation as in §4. Stock deducts automatically.
  - Also: a Materials tab on the log (bags on each feed, "Bag empty", load by lot code with Enter), a recipe card on each spec (standard recipe until the owner gives real shares), bags carried over to the line's next log, finishing posts `issue_to_production` movements against the run, and "Bags on the lines and variance" under Stock. Working assumptions Q46–Q51 are in §11.
- [x] **Slice 7d – Printable log**: a PDF that looks like the current 5.4.1.2 form, for audits and ISO records.
  - Also: "Print log" on every tab of a log and a PDF link per log on the Production list. Page 1 is the header boxes, batches, prestart and start-up checks and the bags loaded (with kg used); the reel sheet starts on page 2, then end-of-run readings, line clearance, comments and sign-off lines. A running log prints marked "in progress". Working assumptions Q59–Q62 are in §11.
- [x] **Slice 7e – Draft plans**: the planner prepares a new plan for both lines as a draft, while the floor, the board's next job and order statuses keep using the live plan, unchanged. **Publish** replaces the live plan in one step; **Discard** throws the draft away. No approval step and no notice on the floor (the owner, 19 Nov 2026).
  - Model: one `PlanDraft` at a time (started by, started at) holding its own copy of every line's blocks (`schedule_blocks.plan_draft_id`, null = live) and each line's queue start. Each copied block keeps `source_block_id`, its live block. `Schedule::Editor` works on the live plan or on a draft; only live edits refresh order statuses. Every live read (floor board, next job, warnings, order statuses, unplanned weight, print) must use the live plan only.
  - Publish, in one transaction: copy the draft's changes onto the live blocks (so a started job keeps its production log), add new blocks, remove live blocks the draft dropped (never a started job), reflow both lines and refresh order statuses. Before publishing, show what changed in reality since the draft began (jobs started, orders cancelled or added) and what will happen to each.
  - Planner UI: "Start a new plan", a draft banner showing who started it and when, Publish / Discard, switch between the draft and the live plan, and print either. Working assumptions Q52–Q55 are in §11.
  - Built as `PlanDraft` (+ `PlanDraftLine` for queue starts), `Schedule::Plan` (live or draft, passed to `Schedule::Editor`, `Schedule::Warnings` and the board) and `Schedule::Publish` (changes per line, notes on what happened meanwhile, one-transaction publish). `Line#schedule_blocks`, `SalesOrderLine#schedule_blocks` and `ScheduleBlock.live` read the live plan only. Cancelling an order takes its jobs off the draft straight away, as well as the live plan.
- [x] **Slice 8 – Dispatch**: pallets from reels, delivery note PDF, mark order dispatched; **Sage CSV export** of dispatched-but-not-invoiced notes.
  - Built as: `Pallet` (worked out from a log's reels and pallet numbers), `DeliveryNote` (`DN-00001`, draft → dispatched, back to draft until exported) with `DeliveryNotePallet` (a pallet goes out once, and its reels are then fixed), `DeliveryNotePdf`, and `SageExport` (Sage 50 Audit Trail Transactions CSV, kept for re-download). Dispatching sets the order `dispatched` once every line has gone in full (or by hand for a short delivery); exporting sets it `invoiced` once all its notes have gone. Customers have a Sage account reference and VAT code. The log PDF's "No. of deliveries" box is filled in. Working assumptions Q63–Q68 are in §11.
- [x] **Slice 8a – Approved computers**: only computers an admin has approved can use Extrudle. the owner's admin account can sign in from any computer and approve the one it's on (the owner, 19 Nov 2026). IP addresses aren't used: every computer on the site shares one public address.
  - `Device`: name, token digest, approved by, last used at, last IP, active. Approving sets a long-lived signed, httponly, secure cookie holding a random token; only its digest is stored. Every request checks the device, not just sign-in, so revoking a computer signs it out at once.
  - `users.sign_in_anywhere` (admins only, set on the owner's account). Admin › Computers lists, renames and revokes them. An unapproved computer sees "This computer isn't approved for Extrudle. Ask an admin to approve it."; password reset still works there, but signing in doesn't.
  - Switched on by a setting, so the demo preview can stay open; on for the real deploy. Working assumptions Q56–Q58 are in §11.
  - Built as `Device` (token digest, approved by, last used and IP, browser, revoked at/by), the `ApprovedComputers` controller concern (runs on every request, after sign-in), `Admin::DevicesController` (Users › Computers) and `users.sign_in_anywhere`. The setting is `REQUIRE_APPROVED_COMPUTERS`: on by default in production, off on the preview (`config/deploy.yml`) and in development and test. The first production admin (`ADMIN_EMAIL`) and the owner's demo account get `sign_in_anywhere`. An admin can't untick their own "sign in anywhere" while on an unapproved computer.
- [x] **Slice 9 – Polish & go-live**: import real specs/customers/suppliers from spreadsheets (CSV importer), Litestream backups to R2 plus a tested restore, user training notes. Printable blank 5.4.1.2 logs as a paper fallback if the system is down.
  - Built as: Master data › Import (`Import::*`: suppliers, materials, customers, product specs with line rates, opening stock; templates, a checked preview, all or nothing; CSV read by `Import::CsvReader`), Litestream in the Docker image and entrypoint (every deploy, stu.daz.codes too since 17 Dec 2026, `config/litestream.yml`), a nightly restore check (`Backup::RestoreCheck`, Users › Backups) and `bin/backup-drill` (a local restore drill with Docker), an in-app Help page by role, and `BlankProductionLogPdf` (Production › Blank paper log, also on the Floor page). Runbooks: `docs/backups.md` and `docs/go-live.md`. Working assumptions Q69–Q72 are in §11.
- [x] **Slice 10 – Drag and drop on the planner** (the owner, 24 Nov 2026; brought forward from Phase 3): drag a job along the week timeline to plan it. A drop **reorders** the queue and the line reflows, so the job runs as near the drop point as the queue allows; it doesn't pin the job at that exact time (Q74). The ▲ ▼ and Edit buttons stay, for precise changes and for keyboard users.
  - Model: `Schedule::Editor#move_to_time(block, time)`. It moves an unlocked block to a queue place worked out from a time: before the first other unlocked block (automatic changeovers aside) whose midpoint is after that time, or to the end. So a drop on the left half of a bar goes before it and on the right half after it; a drop after the last job goes to the end, and one before the queue start goes first. It never puts a job ahead of a started job (that would move it), never changes the queue start, and rebuilds changeovers as usual. Maintenance in the queue is fitted in between blocks the same way (Q80). While dragging a bar, a line marks the join it will go in, labelled with the blocks either side ("Between … and …") and the time of the join; the browser works it out from the board's queue (`PlannerHelper#drag_queue`) by the same rule. Dragging a locked block moves its pinned time instead (`#lock(block, starts_at:)`, snapped to the slot; Q75), shown by a ghost bar. A block can't be fixed at a time that overlaps a started job, since that would push the running job back. Automatic changeovers, started jobs and blocks on a read-only plan can't be dragged.
  - Controller: `PATCH /planner/blocks/:id/drop` with `at` (the drop time) on `ScheduleBlocksController`, using the existing `set_block`, `keep_live_plan_while_drafting`, `done` and `failed`, so it works on drafts and returns the board as a Turbo Stream. The notice says where the job ended up ("SO-00012 now runs Tue 14:00 → Wed 02:30"), as reflow can land it away from the drop point.
  - UI: a `planner-drag` Stimulus controller on the timeline, using pointer events (no SortableJS or other new dependency). Bars that can move get `data-drop-url`; each day's track gets its start time and slot count, so the drop point gives a 30-minute slot and a time (clock-change days still work). A mouse drag starts after a few pixels, so a click still opens Edit; on touch, a press-and-hold starts it, so the timeline can still scroll sideways. While dragging, a ghost bar follows the slot under the pointer with its time, the board is marked busy, and Escape or dropping outside the tracks cancels. The drop submits a hidden form with `requestSubmit()`, so Turbo handles the stream. Drags stay within the week shown; further moves use the buttons or Edit.
  - Queue table: the same controller reorders rows by drag (handle at the start of each movable row), using the existing `move_to` with a `position`.
  - Tests: editor unit tests for `move_to_time` (each half of a bar, past the end, before the start, not ahead of a started job, changeovers rebuilt, on a draft) and for dragging a locked block; controller tests for `drop` (unlocked, locked, live plan while drafting, started job, automatic changeover, floor user refused); system tests dragging a bar with mouse actions and a queue row, on the live plan and in a draft.
  - Also: Help page (Planner section) and CLAUDE.md (planner rules) updated; the Phase 3 item is ticked off here.
  - Built as: `Schedule::Editor#move_to_time`, `ScheduleBlocksController#drop` (`PATCH /planner/blocks/:id/drop`), `PlannerHelper#drag_data` / `#draggable_block?`, and `planner_drag_controller.js` on `#planner_board` (bars on the timeline and ⠿ handles in the queue; a hidden form submits the drop through Turbo). The ghost bar shows the new start time while dragging; resting near the window's top or bottom, or the timeline's sides, scrolls. Queue rows drop only on queued rows (not locked blocks or automatic changeovers). Working assumptions Q74–Q75 are in §11.
- [x] **Slice 11 – Optimise the plan** (Daz, 24 Nov 2026): an **Optimise** button on the planner replans both lines around the orders' required dates, into a draft plan for the planner to check and publish.
  - Model: `Schedule::Optimise.new(draft.plan).call`. Jobs not started, for orders still to make, are reordered and may move to the other line when it has a rate for the spec; order lines with weight still to plan get a job for the rest (Q77). Locked blocks never move; started jobs and other unlocked blocks keep their place in the queue and jobs fill the places between them, except "no orders" blocks, which go after the last job; automatic changeovers are rebuilt and the planner's own unlocked changeovers are dropped (Q79). Urgent orders' jobs go first on their line (Q78). Best means, in order: fewest late orders, fewest minutes late, fewest changeovers, jobs finishing earliest (Q76); ties come out in random order.
  - Method: required-date order (urgent first, ties shuffled), each job on the line where the plan scores best; then moves of one job, a run of same-spec jobs, or a swap of two jobs, kept when the score improves, until nothing does. Several runs from different shuffles (up to 10, within 3 seconds); the best is kept. Times are worked out like `Schedule::Reflow` with integer seconds.
  - Writes through the new `Schedule::Editor#rearrange(queue)` (the line's whole queue in one edit; a job changing line becomes a new block there and its old block comes off, so `Schedule::Publish` adds and removes them).
  - UI: `POST /planner/optimise` (`PlanOptimisationsController`), on the live plan (starts a draft) and on a draft. The notice gives late orders and changeovers before and after, the late orders, jobs added and moved, and order lines no line has a rate for.
  - Tests: `Schedule::Optimise` unit tests (date order, both lines, same-spec runs, urgent first, unplanned order lines, rates per line, locked and started blocks, same seed same plan, publish after a move), controller and system tests. Help page (Prepare a new plan) and CLAUDE.md updated.

- [x] **Slice 12 – Goods in on the floor** (first item of Phase 2, 25 Nov 2026): the floor home gets a big **Goods in** button. Operators pick a delivery from the purchase orders still to come in, receive it on the same form as the office, and print the bag labels straight away. The rest of that Phase 2 item is already on the floor: **Start log**, **Enter reels** (finishing a reel) and **Load material** are on each line's card.
  - UI: `Floor::DeliveriesController` (`/floor/deliveries`): index lists sent and part-received POs, the expected ones first (supplier, PO number, expected date, each material with received and ordered weight; no prices, Q82); show is one PO with a big **Receive goods** button and the bags received against it today, with **Print labels**. `GoodsReceiptsController` lets floor users in (Q81), uses `FloorOrOfficeLayout`, and sends them back to the delivery page after receiving. `LotsController#labels` is open to floor users too (labels only, the rest of Stock stays office-only).
  - Tests: controller tests for the floor deliveries pages and floor goods in (no prices shown, office pages still closed), a system test receiving a delivery on the floor. Help page (floor section) and CLAUDE.md updated.
- [x] **Slice 12a – Lessons from the owner's paper plans** (Daz, 25 Nov 2026): the owner's 5.4.1.1 plans for D1 and D2 (printed 16 Nov 2026, timings added by hand) showed how the lines are really planned. Working assumptions Q88–Q93 are in §11.
  - Changeovers: none are planned on paper (each job starts when the last ends, whatever the spec), so the seeds set both lines to 0 minutes; with 0 no changeover blocks are added (Q88). Existing lines keep their setting until changed under Master data › Lines.
  - Rates: about 500 kg/h on D1 and 570 kg/h on D2, whatever the spec. Lines get an optional **default rate** (`lines.default_kg_per_hour`), used for any spec with no rate of its own there (`ProductSpec#kg_per_hour_on`, `ScheduleBlock#kg_per_hour`); a spec's own rate still wins (Q89). Seeds use the line defaults, with one slower spec.
  - Week orders: "Required w/c 30/11/26". An order can be needed **any day that week** (`sales_orders.required_week`; `required_on` is the Monday). It's late after the end of that Friday (`SalesOrder#due_on`, `#deadline`), for warnings, Optimise, overdue and the order list; it shows as "w/c Mon 30 Nov" (Q90).
  - Delivery site: one customer's "Eastfield – P20424". Orders get an optional **delivery site** (`sales_orders.delivery_site`), shown on the order, the printed plan and the delivery note's Deliver to (Q91).
  - Printed plan: an **Hours** column ("10½", as the owner writes them), and the form's document control (Written by, Authorised by, Issue no., Issue date, from `config/company.yml` `forms`) in a footer repeated on every page, with Page x of y (Q92).
  - Anti-fog: "Anti Fog 2%". Specs get an optional **anti-fog %** (`product_specs.antifog_bp`), on the spec, the printed plan, the production log and the spec import (Q93).
  - Tests: models (week orders, default rates in timing, warnings and Optimise, anti-fog), the printed plan, the delivery note, the order form and `print_hours`. Help and CLAUDE.md updated.
- [ ] **Slice 13 – Orders from emails** (the owner, 25 Nov 2026): turn a customer's order email into a filled-in **New order** form. Every order arrives by email: as a PDF, as a Word attachment, or in the email body. Nothing is saved until someone checks the form and presses Create. No AI and no OCR: the text is read straight from the file, and rules pick out the details (Q83).
  - Before building: get 2–3 real orders from each customer from the owner, to write the rules and tests against (Q83). Added (approved 25 Nov 2026): the `rubyzip` gem for .docx, and `poppler-utils` (`pdftotext`) in the Docker image and on CI.
  - In: Sales orders › **New order from email**. Upload the attachment (.pdf, .docx, .txt or a saved .eml), or paste the email text. Also fill in the sender's address, which is how the customer is found when the text doesn't name them.
  - Text: `OrderReading::Text` gets plain text from each kind. A PDF goes through `pdftotext -layout`, which keeps table columns lined up. For a .docx, the text comes from `word/document.xml`, with table rows kept as rows. Pasted text and .eml bodies are used as they are, with quoted replies removed. A PDF with no text in it (a scan) says so and leaves the form for typing in (Q84). Old .doc files aren't read (Q85).
  - Reading: `OrderReading::Reader` returns each field with its value, a state (`found`, `guessed` or `missing`), and the bit of text it came from.
    - Customer: the sender's address or domain matched against `customers.email`; failing that, a customer name in the text.
    - Customer PO ref: after labels such as "PO", "Order No", "Purchase order" or "Our ref".
    - Required date: after labels such as "Required", "Delivery", "Due" or "Wanted by". UK day-first dates, "w/c 7 Dec" (the Monday; `guessed`) and "Friday" (the next one; `guessed`) are understood. Dates in the past are `guessed`.
    - Urgent: words such as "urgent" or "ASAP" set it as `guessed`.
    - Lines: a spec plus a quantity in kg or t. A spec found by its code is `found`, or by the customer's part number, tool number or product code on the spec. Customers' part numbers often hold the width and thickness (one customer's `569X400-R-C-AM1` is 569 × .400, another's `RPEA/BCL599x415` is 599 × .415, a third's `PA010275670` is .275 × 670, from the owner's paper plans), so a rule per customer can read them. One found by width × thickness (with core, if given) among the customer's past specs is `guessed`, and so is one that matches more than one spec (the choices are listed). Quantity without a unit counts as kg, `guessed`.
    - Customer batch number and price per tonne, where the line gives them.
    - Each customer can have its own layout rules where the general ones don't do (`OrderReading::Layouts::<Customer>`, chosen by customer). They're written from the owner's samples.
  - Form: the normal new order form, filled in. A `guessed` field gets a lemon "Check" marker with what it was read from ("from 'Delivery: w/c 7 Dec'"). A `missing` required field gets an "Empty" marker. Text that looked like an order line but couldn't be read goes in a "Couldn't read" box beside the form, and the email text can be shown beside the form to check against. Saving uses the normal `SalesOrdersController#create`, with its usual validation.
  - Records: an `OrderReading` row keeps the source text, file name, sender, what was read (JSON) and, once saved, the sales order. It's shown on the order ("Made from an email, 25 Nov") and is what the learning enhancement in §8 compares against. The file itself isn't kept (Q86).
  - Tests: text from a sample PDF, .docx and email; the reader on each customer's samples (anonymised fixtures); `found`/`guessed`/`missing` states; a scanned PDF; a system test from upload to a saved order. Help page and CLAUDE.md to update.
- [ ] **Slice 14 – Hosting and failover** (Daz, 3 Dec 2026; before go-live): host on one dedicated server, with a standby at a second provider that can take over in about 15 minutes if the first provider goes down. No load balancer or database replication: SQLite has one writer, so the switch is a deliberate step, never automatic, and two servers never write at once (Q95–Q98).
- [ ] **Slice 15 – Production reports** (Daz, 4 Dec 2026): the production manager's monthly production outputs spreadsheet, kept by the app. Reports › Production shows each line's monthly output, the combined total and the average per running day for a year, as charts in the planner's fruit colours and as tables; a month shows each day with the meter readings and kWh per kg. Output comes from the reels, by production day (from the start of the day shift, 06:00; Q103). Meter readings (kWh per meter per day) are typed in on the floor or in the office and save as they're typed. the production manager's history (Jan 2025 to now) comes in through Master data › Import › Production history (`Import::ProductionHistory`), and fills only days without reels.
  - [x] Daily output by production day, year and month reports with charts (`ProductionReport`, `LineChart`), meter readings, history import.
  - [ ] Learned line rates: kg/h from finished logs per spec and line, shown next to the planner's rate with a button to use it (not changed automatically).
  - Primary: a Hetzner ARM server (CAX21, 4 cores, 8 GB, EU), only for Extrudle (not the shared preview box). Kamal as now, SQLite with Litestream streaming to Cloudflare R2, the nightly restore check on.
  - Nothing needed for recovery lives at Hetzner: DNS on Cloudflare (proxied, so a switch takes effect at once), images on ghcr.io, backups on R2, secrets and the Kamal config in the repo and with Daz.
  - Standby: a small DigitalOcean droplet (London), set up with Docker and the app deployed, but not serving and with no Litestream replication running. DigitalOcean is x86, so images are built for both `linux/arm64` and `linux/amd64` (Kamal `builder.arch`), and CI checks the amd64 build.
  - `bin/failover <standby|primary>`: makes sure the other server is stopped (or unreachable), restores the latest backup from R2 onto the target (`litestream restore`), starts the app there with Litestream replicating again, checks `/up` and the latest order and log, then switches the Cloudflare DNS record to it. Prints each step and stops at the first problem. Switching back is the same command, at a quiet time, once the primary is back.
  - Monitoring: an external uptime check on `/up` (e.g. UptimeRobot) alerting by text and email to whoever runs the failover (Q96), plus the backup check's own alert (Q70).
  - Plant connection: a 4G/5G backup router at the plant (Q97), since losing the plant's internet is the likeliest reason operators can't reach the system.
  - Drill: before go-live, stop the primary, run `bin/failover standby`, check the latest data and that the floor can carry on, then fail back. Repeat every three months and after any change to hosting (`docs/failover.md` records each drill).
  - Docs: `docs/failover.md` (the one-page runbook: when to fail over, the command, what the floor does meanwhile, failing back), `docs/go-live.md` §1 and `docs/backups.md` updated.

- [ ] **Slice 16 – Purchasing and goods in, from the production manager's PO template** (Daz, 21 Dec 2026): his spreadsheet ("Purchase order template": Flow, Raw Materials PO and GRN tabs) sets out how buying and goods in should work. The flow (PO → goods in with QR labels → stock → production scans the bag → stock recalculates) is built already; this slice adds what the template asks for that the app doesn't do yet. Working assumptions Q111–Q118 are in §11.
  - [x] **Supplier "Known as"** (`suppliers.known_as`, optional): the name the floor uses (Neopet for Polymers Trading International AG, Esterpet for Biffa). Pickers, lists and search show "Neopet · Polymers Trading International AG" and sort by the known-as name (`Supplier#display_name`, `.by_name`); the floor's goods in shows the known-as name large with the company name under it; the PO PDF and Sage keep the company name. Imports take a "Trade name" column.
  - [x] **PO lines and completing** (Daz, 23 Dec 2026): each line has a delivery date (defaults to the PO's) and comments, printed on the PO. **Mark as sent** is now **Mark as completed**, shown as Completed; a completed PO can't be changed (Back to draft reopens it), and **Email to supplier** appears only once it's completed.
  - [x] **No sub categories** (Stu, 21 Dec 2026): his list is all the materials there are. Each category is one material of the same name, made and renamed with it; Master data shows one Materials list, pickers and the stock report follow his three lists and order. A migration adds the missing materials.
  - [x] **His category names** (Virgin Polymer, rPET Pellet, rPET Flake, Tray / Trim Regrind, Preform Regrind, Misc Regrind, PE Film for Laminating, Silicone Antiblock, Silicone Emulsion, Antifog, Other), renamed in place by a migration so materials keep their category. Admins already add, rename and reorder them under Master data › Material categories.
  - [x] **16a – Supplier and PO details.** Built as `suppliers.second_email` (`Supplier#emails`), `suppliers.payment_terms` and `purchase_orders.payment_terms` (copied like the incoterm), `purchase_orders.deliver_to` (`site`/`store`, `Company.delivery_places`, `PurchaseOrder#receipt_location`), `purchase_orders.raised_by_id` (Raised by on the page, Contact on the PDF), and `purchase_order_lines.pallets` + `per_pallet_g` (`per_pallet_kg`; the pallets win over a typed total; `pallet_total_controller.js` fills it in live). **Copy** on a line pre-fills Add a line (`?copy=`).
    - Suppliers get a second email address (`suppliers.email_2`) and default payment terms (`suppliers.payment_terms`, free text, e.g. "30 days end of month").
    - POs get **Payment terms** (copied from the supplier, editable), **Deliver to** (`purchase_orders.deliver_to`: our site or the off-site store, with both addresses in `config/company.yml`; Q113) and **Raised by** (`purchase_orders.created_by_id`, the signed-in user). The PDF's "Deliver to" box and payment terms follow; goods in starts on the PO's location (storage for the off-site store).
    - PO lines can be entered as **pallets × kg per pallet** (`purchase_order_lines.pallets`, `pallet_g`), and the total kg is worked out from them; the total alone still works. Pallets show on the PO, the PDF and the floor's delivery list. A **Copy line** button helps when buying 4–8 containers of virgin polymer at once.
  - [x] **16b – Email the PO to the supplier** (answers Q24; built 21 Dec 2026 as `PurchaseOrder::Email` and `PurchaseOrderMailer`, with `purchase_orders.emailed_at/_to/_by_id`; live once `credentials.smtp` is set, docs/go-live.md): an **Email to supplier** button on a draft or sent PO sends the PDF to the supplier's one or two addresses, copied to the person sending it and with replies going to them, and marks a draft as sent. The PO records when and to whom (`emailed_at`, `emailed_to`) and shows it. Uses the existing SMTP setting (`credentials.smtp`, `config/environments/production.rb`) with a sending address on the company's own domain (Q116). Without SMTP set up the button isn't shown, and downloading the PDF works as now.
  - [x] **16c – Goods received check (GRN)** (built 21 Dec 2026: `GoodsReceipt`, made by `Stock::Receipt` when goods in passes one; `GoodsReceiptMailer#query`; `GoodsReceiptQueriesController` clears a query; `receipt_check_controller.js` shows what's due against what's entered; units and weight are always worked out from the bags, so bag-by-bag weighing (Q26) stays; **Unloaded by** is a free-text name until staff are added under Users › Staff): every delivery received becomes a `GoodsReceipt` (PO, received on, **unloaded by** from the staff list, units on the vehicle, total weight, **matches the PO?** yes/no, comments, user), and its bags point to it (`lots.goods_receipt_id`).
    - The floor's delivery list reads like his example: PO number · known-as name · expected date · category · kg (and pallets).
    - The receive form shows what the PO expects (pallets and kg still to come) next to what's entered, with the difference, then asks "Does this match the purchase order?" A No needs a comment.
    - A No emails the person who raised the PO (16b's mailer) and marks the PO **Query** on the office lists until someone clears it (Q114, Q117).
  - [x] **16d – Labels**: two labels per bag (`config/company.yml` `labels_per_bag`, 2; `Company.labels_per_bag`; Q118), so a sheet of 8 holds 4 bags. Weight per bag is still each bag's weighed weight. The label sheet (`lots#labels`) takes `copies` (labels per bag) and `skip` (**Start at label**, to use up a part-used sheet). The floor can **reprint one label**: **Reprint** next to each bag on the delivery's page, or **Reprint a label** (`/floor/labels`, `Floor::LabelsController`) by typing or scanning a lot code (`Lot.lookup` takes the number alone too).
  - [ ] **16e – "Manually managed" materials** (categories 6–9: silicone antiblock, silicone emulsion, PE film, other): only categories 1–5 get bag-by-bag tracking with QR labels (Q115). Working assumption until Stu answers: a category gets a `tracked` setting (on for feed stock, off for additives and laminates, changeable by admins). Untracked materials are still bought on POs and received as one lot per delivery with no labels, and their stock is corrected by a count. This conflicts with Q51 (additive bags go on the Additives feed), so it waits for his answer. **Not needed for now** (Daz, 21 Dec 2026): assume these bags are labelled and scanned like the rest (Q115).
  - Order of work: 16a, 16b, 16c, 16d, then 16e only if Stu says manually managed bags aren't scanned (Q115). 16b needs SMTP details before it can go live; 16c's warning email needs 16b.

## 7. Phase 2 — Shop floor & scanning
- [ ] `/floor` touch UI: big-button screens for "Load material", "Start run", "Finish reel", "Goods in". Start, reels and materials are on the floor board already; goods in is Slice 12.
- [ ] Scanner input: a Stimulus controller that captures fast keyboard input ending in Enter and routes it (lot code → lot, reel code → reel).
- [ ] Zebra ZPL label printing for goods-in bags, reels and pallets (per-customer label templates from spec labelling instructions).
- [ ] Hopper/drier load tracking by scan.
- [ ] Offline tolerance: queue scans locally if the Wi‑Fi drops (only if it turns out to be a real problem).

## 8. Phase 3 — Smarter planning & integration
- [ ] Changeover matrix (spec A → spec B minutes; width/thickness/silicone changes).
- [ ] ~~Drag-and-drop planner (Stimulus + SortableJS).~~ Brought forward as Slice 10, with no SortableJS.
- [ ] Material requirements: plan × recipes vs stock + open POs → shortfall report and suggested POs.
- [ ] Sage API integration (confirm Sage product first) — push customers and invoices.
- [ ] Reports: tonnes per line/week, scrap %, recycled content % per order (useful for Plastic Packaging Tax evidence), lot traceability (finished reel → every input lot and supplier, and the reverse).
- [ ] Job costing: material cost from lot prices + line hourly cost.
- [ ] **Orders by forwarding** (after Slice 13): forward an order email to an address such as `orders@…`. Rails' built-in Action Mailbox receives it, through an inbound email service such as Postmark, Mailgun or Resend. It reads the email and attachments as in Slice 13 and lists it under Sales orders › **From email** as a draft to check, with the filled-in form a click away. Only senders matching a customer, or a set list, are read; anything else is held for the office (Q87).
- [ ] **Reading orders better over time** (after Slice 13):
  - **Saving what each customer uses.** Keep the codes, descriptions, labels and phrases each customer uses (`customer_product_codes`: customer, their code or description, our spec), so "BF-700-250" or "700 x 250 clear" from Brightform reads as `found`, not `guessed`. They can also be edited by hand on the customer page.
  - **Learning from corrections.** When an order made from an email is saved, compare what was read (`OrderReading`) with what was saved. A corrected spec adds or updates that customer's code for it. A corrected PO ref or date records the label it was next to. Corrections show in a list for the office to accept or drop, so one mistake doesn't teach a wrong rule.
  - **"Same again".** Phrases such as "same again", "repeat order", "as last time" or "same as PO 4512" start from that customer's last order (or the one named), copying its lines, with quantities and the required date read from the email where given and flagged "Check" where copied.

## 9. Phase 4 — Nice to have
- [ ] Machine data (line speed, output) via the line PLC/OPC UA if the equipment supports it.
- [ ] Customer portal: order status and delivery notes.
- [ ] Dashboards on a plant TV (Turbo Streams live updates).

---

## 10. Using Claude Code well on this project
- Keep `CLAUDE.md` and `PLAN.md` at the repo root. CLAUDE.md holds the stack, domain rules and design rules.
- Start each session with: *"Read CLAUDE.md and PLAN.md. Plan Slice N, show me the plan, then build it with tests."*
- Use plan mode for Slices 3, 4 and 7 (the tricky ones).
- Commit after each slice. Small slices = easy review.
- Give Claude real sample data early (anonymised specs, a real PO, the production record sheet) — it makes the forms right first time.
- Show your friend the planner after Slice 4. That's the moment to catch wrong assumptions.

## 11. Questions for the owner, with working assumptions
We're building ahead of some answers. Each question has a **best guess** that the app uses for now, plus where it shows up, so it's quick to correct. When an answer comes back, tick the box, write the answer under it, and fix anything listed in **Update**.

- [ ] **Q1. Which Sage exactly (Sage 50 / Sage Business Cloud / Sage 200)?**
  - Guess: Sage 50 with its Audit Trail Transactions CSV import (sales invoices, type SI), built in Slice 8. Order lines have an optional price per tonne so the export has amounts to send; a note without one waits.
  - Update: Slice 8 export format. Drop `sales_order_lines.price_per_tonne_cents` if Sage prices invoices itself.
- [ ] **Q2. Rough kg/hour per line for typical specs? Does it vary much by width/thickness?** (Log 731: 10,040 kg in ~52 h including a gap. Was that a stop?)
  - Guess: 150–230 kg/h, a bit faster on D1. Seeded per spec as `LineRate`s.
  - Update: `db/seeds.rb` rates, plus the real rates entered on each spec page.
- [ ] **Q3. Typical changeover times? Do they depend on what changes (micron, width, silicone)?**
  - Guess: a flat 60 min on D1 and 90 min on D2 (`lines.default_changeover_minutes`). There's no spec-to-spec matrix until Phase 3. Update 25 Nov 2026: the owner's paper plans plan none at all (see Q88).
  - Update: line settings and seeds. Bring the changeover matrix forward if it varies a lot.
- [ ] **Q4. A sample delivery note and the current reel/pallet labels.**
  - Guess: the Slice 8 delivery note is laid out from the fields we hold: our details, customer and delivery address, our order and their PO, haulier and vehicle, one row per pallet (reels, reel numbers, net kg), totals and a "received in good condition" box. Labels are still Phase 2.
  - Update: `DeliveryNotePdf` to match his sample.
- [ ] **Q5. Is "Virgin Co‑Ex" the shared capping polymer? One shared hopper, or split into each line?**
  - Guess: yes, Co‑Ex is the capping layer, fed from one shared hopper. Seeded as the "Capping polymer" category.
  - Update: §4 allocation design (Slice 7c) if each line has its own hopper.
- [ ] **Q6. What % of each stream (Co‑Ex / Main‑Ex / PCW / Regrind) goes into a typical spec? Do recipes vary by spec?**
  - Guess: a standard recipe of Co-Ex 15%, Main-Ex 50%, PCW 25%, Regrind 10%. **Changed (Daz, 3 Dec 2026):** the recipe goes on the job, not the spec. The planner sets it on each job (a new job starts with the last recipe used for that spec, else the standard mix), the log copies it when it starts, and the floor can change it there. The demo's first BF-700-250 job has its own (12/48/30/10).
  - Update: `Recipe::STANDARD_BP` for the real standard shares.
- [ ] **Q7. How is regrind made and labelled today? Is it weighed into bags?**
  - Guess: edge trim is reground into weighed bags with our own lot codes. Seeded as the in-house material "Regrind chip".
  - Update: Slice 6/7c lot handling for regrind.
- [ ] **Q8. Who uses it: office only at first, or operators too? How many users?**
  - Guess: office and floor from the start, about 10 users, with roles admin/office/floor.
- [ ] **Q9. Does he need recycled-content % reporting (Plastic Packaging Tax / customer certificates)?**
  - Guess: yes, later (Phase 3 reports). Nothing to build yet.
- [ ] **Q10. Is the second line "D2"? Do both lines use the same forms?**
  - Guess: yes, D1 and D2, and both use forms 5.4.1.1 and 5.4.1.2.
  - Update: line names in seeds or on the Lines screen.

### Slice 2 (sales orders) assumptions
- [ ] **Q11. How are our order numbers written?** Guess: `SO-00001`, then `SO-00002` and so on. The customer's own PO ref (e.g. `M15159`) is stored separately. Update: `SalesOrder.next_number`.
- [ ] **Q12. Is the required date per order or per line?** Guess: per order. If one order can have lines due on different dates, move `required_on` onto `sales_order_lines`.
- [ ] **Q13. Is the order quantity exact, or is ± some % acceptable?** Guess: a target in kg with no tolerance stored. Update: add `tolerance_bp` to lines if over- or under-runs are agreed per order.
- [ ] **Q14. Can one customer PO cover several specs?** Guess: yes, one order with several lines (one spec per line).

### Slice 3 (planner) assumptions
- [ ] **Q15. Does a job pause for planned maintenance or an engineer visit and carry on afterwards?** Guess: no. Jobs aren't split. A job that won't finish before a locked block starts moves after it, and the line shows as idle (warning). Update: `Schedule::Reflow#first_free_start` would split jobs instead.
- [ ] **Q16. When is a job "late"?** Guess: when it finishes after the end of the order's required day (UK time), with no allowance for QA, packing or transport. Update: `Schedule::Warnings#late` (add a buffer, or compare with the start of the day).
- [ ] **Q17. Is a changeover needed between two jobs for the same spec?** Guess: no. A changeover is only added automatically between jobs for different specs, using the line's default minutes. Update: `Schedule::Editor#needs_changeover?`, and the Phase 3 changeover matrix.


### Slice 5 (purchasing) assumptions
- [ ] **Q18. How are our PO numbers written, and is there a current number to carry on from?** Guess: `PO-00001`, then `PO-00002`, separate from sales orders. Update: `numbered_with "PO"` in `PurchaseOrder`, or seed the first number.
- [ ] **Q19. What company details go on a PO?** (company name, address, delivery address if different, phone, purchasing email, VAT and company numbers, standard terms.) Guess: placeholders ("Extrudle Demo Ltd") plus a short terms paragraph asking for our PO number on paperwork, labelled bags and a CoA with each delivery. Update: `config/company.yml`.
- [ ] **Q20. Are all materials bought per tonne in the supplier's currency? Is VAT shown?** Guess: yes, a price per tonne in the PO's currency (taken from the supplier, changeable until lines are added), net of VAT, with no VAT line on the PO. Each line total is rounded to the nearest penny/cent and the PO total is the sum of the lines. Update: `PurchaseOrderLine#total_cents` and the PDF if additives are priced per kg or VAT should be shown.
- [ ] **Q21. One delivery date per PO, or per line / call-offs?** (e.g. 88 t of JADE delivered as 4 × 22 t loads.) Guess: one expected delivery date per PO; call-offs are separate POs. Update: move `expected_on` to `purchase_order_lines` or add a deliveries table.
- [ ] **Q22. What happens when a PO changes after it's been sent?** Guess: only drafts can be edited. A sent PO is taken "back to draft", changed and sent again under the same number. There's no revision number or approval step. Update: `PurchaseOrder::EDITABLE_STATUSES`, and add a revision if suppliers need "PO-00012 rev 2".
- [ ] **Q23. Is the same material bought from more than one supplier?** Guess: yes, it can be. A PO line can use any bought-in material; the supplier's own materials are listed first. Update: `material_options_for` in `PurchaseOrdersHelper` if POs should only list that supplier's materials.
- [x] **Q24. How do POs get to suppliers, and does anyone approve them?** Guess: office staff download the PDF and email it themselves, then (or before) click "Mark as sent". No approval step, and the app doesn't send email. Update: add a mailer (Resend/SMTP) or an approval status if needed. **Answered (the production manager, 21 Dec 2026, PO template):** an "email to supplier" button, to up to two addresses per supplier (Slice 16b). Still no approval step.

### Slice 6 (goods in and stock) assumptions
- [ ] **Q25. Is every bag/octabin its own lot with its own label?** Guess: yes. Each bag gets a lot code and label, and keeps the supplier's batch number and bag number (the log's "JADE bag 939"). Update: `Stock::Receipt` if a whole delivery should be one lot.
- [x] **Q26. How are bags weighed at goods in?** Guess: we take the total net weight from the delivery note and split it evenly across the bags. A bag found to be different is corrected with "Adjust weight". Update: `Stock::Receipt` to take a weight per bag if each bag's label shows its own net weight. **Answered (the owner, 3 Dec 2026):** each bag is weighed one by one at goods in. The goods in form takes a weight per bag (`Stock::Receipt#bag_weights`) and the delivery is their total; imports and opening stock can still split a total evenly.
- [ ] **Q27. When is a PO line complete?** Guess: when at least the ordered weight has arrived. Over-deliveries are accepted. A short delivery stays "part received" until someone clicks "Close short". Update: `PurchaseOrder#refresh_receipt_status!` if there's an agreed tolerance (e.g. ±2%).
- [ ] **Q28. What are the stock locations in practice?** (Where is "storage"? Is stock ever held at the supplier or bought while in transit? Do you need named bays, silos or the drier?) Guess: the four fixed locations from the plan (on site, storage, at supplier, in transit), and bags always move whole. Update: `Lot::LOCATIONS`, or a locations table if he needs named places.
- [ ] **Q29. What labels can he print on today?** Guess: A4 sheets of 8 sticky labels (99 × 68 mm, Avery L7165 layout) on an ordinary printer, until Zebra label printers arrive in Phase 2. Update: the `.lot-sheet` CSS for a different sheet.
- [ ] **Q30. Is there an existing lot or bag numbering scheme we should use?** Guess: our own codes, `L-2026-000123`, restarting each year; the supplier's batch and bag numbers are kept alongside. Update: `Lot.next_codes`.
- [ ] **Q31. Who does goods in?** Guess: office staff, and operators on the floor screens since Slice 12 (Q81). Update: allow `floor` in `GoodsReceiptsController` if operators receive deliveries.
- [ ] **Q32. How will opening stock be counted at go-live?** Guess: a stock count of every bag on site, entered with "Add stock without a PO" (one entry per material and batch), and labelled then. Update: Master data › Import › Opening stock (Slice 9) takes the count as a CSV.

### Slice 7a (production log) assumptions
- [ ] **Q33. How are despatch numbers handed out?** Guess: one per production log, counting up from the highest so far. Whoever starts the first log types in the next paper number (e.g. 732); after that it fills in by itself. Update: `ProductionRun.next_despatch_number`.
- [ ] **Q34. Is there one log per planned job, and only one log running on a line at a time?** (Or does a long job get a new log per day, shift or delivery?) Guess: one log per job, one running log per line. Update: `ProductionRun#one_running_log_per_line` and the unique `schedule_block_id`.
- [ ] **Q35. What exactly are the prestart checks on the form?** Guess: "Previous documents and labels removed" and "Previous product cleared from the line", answered Yes/No by the technician. Update: `ProductionRun::Checklist::YES_NO`.
- [ ] **Q36. What are the width and thickness tolerances? Do they vary by customer or spec?** Guess: width ±2 mm and thickness ±5% (238–262 µm for 250 µm), for every spec. Update: `ProductionRun::Checklist` constants, or tolerance fields on `ProductSpec`.
- [ ] **Q37. When are width and thickness measured?** Guess: at start-up (as many readings as they like) and again at the end of the run (Slice 7b). Update: `ProductionRun::Checklist::MEASURED_STAGES`, or readings per reel in Slice 7b.
- [ ] **Q38. Should starting a run change the plan?** Guess: no. The order goes "in production" and the job can't be removed from the plan, but the planner re-times the line if the job started early or late. Update: `ProductionRun::Start` could lock the job at its real start time.
- [ ] **Q39. Who fills in the log?** Guess: the technicians on a floor screen (floor users see it in large type); the office can read and correct it. Technicians are typed names, not user accounts. Update: `technician_days`/`technician_nights` would become users if each technician signs in.

### Slice 7b (reels and finishing) assumptions
- [ ] **Q40. What are the end-of-run and line clearance checks on the form?** Guess: width and thickness measured on the last reel, then "Materials cleared from the line", "Log, labels and documents removed" and "Line cleared for the next micron", each Yes/No. Update: `ProductionRun::Checklist::YES_NO["line_clearance"]`.
- [ ] **Q41. What has to be done before a log is closed?** Guess: at least one reel, both end readings, every line clearance check answered Yes, and a comment or corrective action if an end reading is out of tolerance. Update: `ProductionRun#finish_problems`.
- [ ] **Q42. How are pallets numbered?** Guess: 1, 2, 3… within each despatch. The next reel goes on the same pallet until it holds the spec's reels per pallet (one reel per pallet if the spec doesn't say); the technician can change it. Update: `ProductionRun#suggested_pallet_no`, and Slice 8 when pallets get their own records.
- [ ] **Q43. How are mistakes on the reel sheet corrected? Can a finished log be reopened?** Guess: any reel can be edited (with a note) while the log is open; only the last reel can be removed, so numbers stay in sequence; finished logs can't be reopened. Update: `ReelsController#destroy`, and an admin "reopen" if needed.
- [ ] **Q44. What do the length and initials columns mean?** Guess: length in whole metres from the winder counter, optional; initials are whoever checked the reel against the spec, carried over from the last reel. Update: make length required, or initials a signed-in user.
- [ ] **Q45. What should a log's progress be measured against?** Guess: the whole order line ("of 20 t ordered"), so a line split into two jobs shows each run at about 50% when its job is done. Update: `ProductionRun#percent_of_order` could use the job's planned weight (`schedule_block.planned_g`) instead, or show both.

### Slice 7c (material loads and allocation) assumptions
- [x] **Q46. Should material used be the reel weight, or more to allow for edge trim and scrap?** Guess: the weight of reels made, split by the recipe. Trim and scrap show up as each bag's variance when it's marked empty. Update: `ProductionRun::MaterialUse#feed_totals` (add a scrap % per line or spec). **Answered (the owner, 3 Dec 2026):** trim and scrap come off stock. They are weighed per run and entered on the End of run tab (`production_runs.scrap_g`, needed before finishing, 0 allowed); material used is reels plus scrap, split by the recipe (`ProductionRun#material_used_g`). It is written off, not made into regrind lots (Q7 still open).
- [ ] **Q47. When one log ends and the next starts on the same line, do the bags on the feeds carry on?** Guess: yes. Bags still on the feeds (not marked empty) are added to the next log on that line from reel 1, marked "From last log". Update: `ProductionRun::Start#carry_over_bags`.
- [ ] **Q48. When a new bag goes on a feed, is the last one always empty?** Guess: usually. The box "The bag it replaces is empty" is ticked by default; untick it for a part-used bag coming off, which stays in stock with its book weight. Update: the default of `ProductionRun::LoadMaterial#previous_empty`.
- [ ] **Q49. Can the same Co-Ex bag feed both lines at once?** (Follows on from Q5.) Guess: yes, Co-Ex only: the same bag can be recorded on both lines' logs, and each log is allocated its share. Any other bag is on one feed of one line at a time. Update: `MaterialLoad::SHARED_FEEDS`.
- [ ] **Q50. What variance on a bag is worth looking into, and who checks?** Guess: the office looks at "Bags on the lines and variance" under Stock; more than 5% either way is flagged. Update: `Stock::Variance::FLAG_BP`.
- [x] **Q51. Are additives (antiblock, silicone, masterbatch) taken off stock too?** Guess: not yet. Their batch numbers are written on the log header (Slice 7a) and they aren't fed through the four feeds, so their stock is corrected by stock counts. Update: add additive feeds and shares to the recipe. **Answered (the owner, 3 Dec 2026):** additives come off stock. Their bags go on a new **Additives** feed (`MaterialLoad::FEEDS`, chosen by the material category kind `additive`), and the job's recipe gives the additives share. A job with no recipe of its own (and no earlier log for the SKU) starts from the standard mix with the spec's antiblock and anti-fog percentages on Additives, taken out of Virgin Main-Ex (`Recipe.standard_for`; working assumption, check with the owner).

### Slice 7d (printable log) assumptions
- [ ] **Q59. Could we have a scan of a filled-in form 5.4.1.2 (both pages)?** Guess: A4 portrait laid out from the fields we know: page 1 is the header boxes, batch numbers, prestart and start-up checks and the material bags; page 2 starts the reel sheet, then the end of run and sign-off. Update: `ProductionLogPdf` to match the paper layout.
- [ ] **Q60. Does a printed log need signing for ISO, and by whom?** Guess: the app records who started and finished the log, and the printout has two signature lines: the technician and a QA check. Update: `ProductionLogPdf#sign_off`.
- [ ] **Q61. Should a log that's still running be printable?** Guess: yes (e.g. to hand over at a shift change), with every page marked "In progress: not the final record". Update: allow only finished logs in `ProductionRunsController#show`.
- [ ] **Q62. How are logs kept for audits: printed and filed, or kept in the app?** Guess: kept in the app. A finished log can't change, so its PDF is made fresh each time and always reads the same. Update: save a copy of the PDF when a log is finished if auditors need the exact file, and agree how long logs are kept.

### Slice 7e (draft plans) assumptions
- [ ] **Q52. While a draft is open, can the live plan still be changed?** Guess: not by the planner: the live plan is read-only until the draft is published or discarded. Starting a job and cancelling an order still work, because the factory doesn't stop. Update: `ScheduleBlocksController#keep_live_plan_while_drafting`.
- [ ] **Q53. Who can start, publish or discard a draft?** Guess: anyone who can use the planner (admin and office). There's one draft at a time and anyone can carry on with it. Update: the roles on the draft plan controller.
- [ ] **Q54. What happens to a draft that's never published?** Guess: it stays until someone publishes or discards it; the planner shows how old it is. Update: discard drafts automatically after a number of days.
- [ ] **Q55. What does publishing do with what happened meanwhile?** Guess: a job started since the draft began stays as it really is (it can't be moved or removed); jobs for orders cancelled meanwhile come off the draft as soon as the order is cancelled; orders added meanwhile appear under "Orders to plan" in the draft. All of this is listed before Publish. Update: `Schedule::Publish` (`#notes` and `#publish_line`).

### Slice 8 (dispatch and Sage) assumptions
- [ ] **Q63. Which Sage nominal code and VAT codes do sales go to?** Guess: nominal 4000, department 0, VAT code T1 (20%) for UK customers and T4 (0%) for EU customers, set per customer with their Sage account reference. Update: `config/sage.yml` and each customer's Sage fields.
- [ ] **Q64. When is a pallet ready to go?** Guess: once its log has finished, a later pallet has been started, or it holds the spec's reels per pallet. Pallets can go out while a long run carries on (up to 3 deliveries a log). Update: `Pallet#complete?`.
- [ ] **Q65. How are delivery notes numbered?** Guess: our own `DN-00001`, `DN-00002`… separate from despatch numbers, as one load can carry pallets from more than one log. Update: `numbered_with "DN"` in `DeliveryNote`.
- [ ] **Q66. When is an order "dispatched"?** (Follows on from Q13.) Guess: once every line has gone out in full by weight. A short delivery is closed by hand ("Mark dispatched" on the order); over-runs are fine. Update: `SalesOrder#refresh_dispatch_status!`.
- [ ] **Q67. How should invoices go into Sage?** Guess: one invoice line per spec on each delivery note, at the order's price per tonne, dated the dispatch date, with the delivery note number as the reference and their PO as the extra reference. Non-GBP customers are exported in their own currency, leaving the exchange rate to Sage. Update: `SageExport.rows_for`.
- [ ] **Q68. Who does dispatch: the office or the warehouse?** Guess: the office, on the office screens; nothing on the floor screens yet. Update: the roles on `DispatchController`, `DeliveryNotesController` and `SageExportsController`.

### Slice 8a (approved computers) assumptions
- [ ] **Q56. Who can sign in from a computer that isn't approved?** Guess: only the owner's admin account. Any admin can approve the computer they're signed in on, but only from an approved one or as the owner. Update: `users.sign_in_anywhere` and `Admin::DevicesController`.
- [ ] **Q57. Phones and tablets?** Guess: approved the same way as any computer, one browser at a time. Clearing the browser's data or using a different browser counts as a new computer and needs approving again. Update: nothing; it's how the cookie works.
- [ ] **Q58. Should the preview at stu.daz.codes require approval too?** Guess: no, so the owner can show it to people; it's switched on for the real deploy. Update: `REQUIRE_APPROVED_COMPUTERS` in `config/deploy.yml`.

### Slice 9 (go-live) assumptions
- [ ] **Q69. What spreadsheets are there for customers, suppliers, specs and stock, and what are the columns called?** Guess: they can be saved as CSV and their columns renamed to match our templates (common alternative names are understood). Customers, suppliers and materials are matched by name, specs by code; an import never clears a field. Update: the columns and aliases in `app/models/import/*.rb`.
- [ ] **Q70. How long should backups be kept, and who should hear if one fails?** Guess: 30 days, restorable to any moment, with the latest backup restored and checked every night. A failed check shows under Users › Backups; nobody is emailed yet. Update: `retention` in `config/litestream.yml`, and add a mailer to `BackupRestoreCheckJob`.
- [ ] **Q71. Who needs training, and how?** Guess: the in-app Help page by job (floor, office, admin), a walk-through with each team, and the first week run on paper and in Extrudle side by side. Update: `app/views/help/show.html.erb`.
- [ ] **Q72. Blank paper logs: how many reels should fit, and what happens to them afterwards?** Guess: two A4 pages with 22 reel rows (most jobs are 10–20 reels). They're typed into Extrudle once it's back and kept with the printed log. Update: `BlankProductionLogPdf::REEL_ROWS`.
- [ ] **Q73. Planner colours: how should urgent jobs stand out once jobs are colour coded?** Guess: colour is only the customer's (lime unless chosen) or the job's own, and lemon is an ordinary choice. Urgent jobs get a black double border (its outer line red when late), which isn't one of the colour options, and keep the URGENT tag on bars of 3 hours or more. Colours are on the planner screen only, not the printed 5.4.1.1 plan. Update: `PlannerHelper#urgent_border`.

### Slice 10 (drag and drop) assumptions
- [ ] **Q74. When a job is dragged to a time, should it go into the queue there or be pinned at that exact time?** Guess: into the queue (chosen 24 Nov 2026, to confirm with the owner): jobs keep running back to back, so the job lands as near the drop point as the queue allows and everything after it reflows. Pinning stays on the Edit page. the owner (25 Nov 2026): yes, fitting in between and shunting the rest along is what he wants; still to ask whether a fixed job in the way should move too (Q94). Update: `ScheduleBlocksController#drop`.
- [ ] **Q75. What does dragging a locked block (maintenance, an engineer visit, a locked job) do?** Guess: it moves the block's pinned start to the slot it was dropped on, and the queue reflows around it. Update: `ScheduleBlocksController#drop`.

### Slice 11 (optimise the plan) assumptions
- [ ] **Q76. What does "optimal" mean for the plan?** Guess: in order, the fewest late orders, then the fewest minutes late in all, then the fewest changeovers, then jobs finishing as early as possible. Jobs that tie on all four come out in random order, so pressing Optimise again can give a different plan that's just as good. Update: `Schedule::Optimise::Score`.
- [ ] **Q77. Should Optimise also plan orders that aren't on the plan yet?** Guess: yes, every order line still to make gets a job for its unplanned weight, on a line with a rate for its spec. Lines no line has a rate for are listed and left off. Update: `Schedule::Optimise#add_unplanned_tasks`.
- [ ] **Q78. Do urgent orders always go first?** Guess: yes, their jobs go ahead of every other job not started on their line, whatever the dates. Update: `Schedule::Optimise#allowed_places`.
- [ ] **Q79. What happens to blocks Optimise can't move?** Guess: locked blocks keep their time; started jobs, maintenance and "no orders" blocks in the queue keep their place in it. Changeovers the planner added by hand are dropped, because the job order around them changes; automatic ones are rebuilt. Update: `Schedule::Optimise#read_line`.
- [x] **Q80. Should dragging maintenance fix it at the time it's dropped on?** Answer (the owner, 25 Nov 2026): no. He wants to drop a job or maintenance between two jobs and have everything after it shunted along, so nothing needs rearranging. Maintenance in the queue is fitted in like a job; the line shown while dragging says which two blocks it goes between. Fixing at a time was tried the same morning and left gaps. To fix maintenance at a time, tick **Fix at a time** on its Edit page; a locked block can't be fixed over a job that has started. Update: `ScheduleBlocksController#drop`.
- [ ] **Q94. When a block is fitted in and the jobs after it shunt along, should a job fixed at a time move too?** Guess: no, fixed blocks stay put and the queue flows round them (a job that doesn't fit before one goes after it). The demo seeds lock nothing for now. Update: `Schedule::Reflow`.

### Slice 12 (goods in on the floor) assumptions
- [ ] **Q81. Can operators do goods in?** Guess: yes, any signed-in user, on the floor screens, against a purchase order that's been sent. Stock without a PO (opening stock, regrind), adjustments and moves stay in the office. Update: `GoodsReceiptsController`, `Floor::DeliveriesController`.
- [ ] **Q82. What should operators see of a purchase order?** Guess: supplier, PO number, supplier's reference, expected date, and each material's ordered and received weight. No prices or incoterms. Update: `app/views/floor/deliveries`.

### Slice 13 (orders from emails) assumptions
- [ ] **Q83. What do customers' orders look like?** Guess: each customer's system sends the same layout every time (PDF, Word or email body), so general rules plus a few per-customer rules read most of them; free-text emails are filled in as far as they go and typed in for the rest. Needed from the owner before building: 2–3 real orders from each customer. Update: `OrderReading::Reader` and `OrderReading::Layouts`.
- [ ] **Q84. Do any orders arrive as scans or photos?** Guess: no. A PDF with no text says so and the order is typed in; OCR or Claude could be added later if scans turn up. Update: `OrderReading::Text`.
- [ ] **Q85. Does anyone still send old Word (.doc) files?** Guess: no, only .docx. Saving one as .docx or PDF, or pasting the text, works around it. Update: `OrderReading::Text`.
- [ ] **Q86. Should the original email or file be kept with the order?** Guess: the text read from it is enough (kept in `OrderReading`); the email stays in the office mailbox. Keeping files would need Active Storage on the `storage/` volume. Update: `OrderReading`.
- [ ] **Q87. Who should forwarded emails be accepted from?** Guess: addresses whose domain matches a customer's email, plus a set list; others wait for the office to accept or delete them. Update: the forwarding mailbox (§8).

### Slice 12a (the owner's paper plans) assumptions
From the owner's 5.4.1.1 plans for D1 and D2, printed 16 Nov 2026 with timings written on.
- [ ] **Q88. Is no time planned for changeovers?** Guess: yes. On paper each job starts when the one before ends, even when the width and thickness change (D1 page 4: 12am → 10am → 8pm → 12am → 6am over five different specs), so the seeds set both lines to 0 minutes and no changeover blocks are added. Is a changeover done on the run, or is the time just not written down? Update: Master data › Lines (changeover minutes), or bring the changeover matrix forward (Q3).
- [ ] **Q89. Is each line's rate the same for every spec?** Guess: mostly. D1 runs at 500 kg/h and D2 at about 570 kg/h (4 t in 7 hours) whatever the spec; one customer's 10 t of 500 kg rolls on D2 was planned at 500 kg/h. Each line gets a default rate, used for any spec with no rate of its own; a spec's own rate wins. Update: Master data › Lines (default rate) and spec rates.
- [ ] **Q90. What does "Required w/c 30/11/26" mean?** Guess: any day that week, so it's late only after the end of that Friday (UK time). Should it be the Sunday, or a particular delivery day? Update: `SalesOrder::WEEK_DAYS_ALLOWED`.
- [ ] **Q91. Do other customers have more than one site?** Guess: only one customer's two sites so far. The site is typed on each order and goes on the delivery note under the customer's address. If customers have fixed sites with their own addresses, they could become a list per customer. Update: `sales_orders.delivery_site`.
- [ ] **Q92. Should every printout carry the form's document control?** Guess: the printed plan shows form 5.4.1.1's Written by A Writer, Authorised by B Approver, Issue 1, 30-9-25 (as on the owner's copies), with page numbers. Production logs (5.4.1.2) could do the same once we have their details. Update: `config/company.yml` `forms`.
- [ ] **Q93. How should anti-fog be recorded?** Guess: as a percentage on the spec (2%), like silicone, with which side in the packaging notes ("label which side the anti-fog is on"). Is it a masterbatch to add to the recipe and track as stock? Update: `product_specs.antifog_bp`, and recipes if it's a material.

### Slice 14 (hosting and failover) assumptions
- [ ] **Q95. Where should Extrudle be hosted?** Guess: a Hetzner server in the EU as the primary, with a standby at DigitalOcean (London) and backups on Cloudflare R2, about £20–25 a month in all. Not a server in the office (nobody on site to look after it) and not two live servers (SQLite has one writer; that would mean Postgres). Update: Slice 14 and `config/deploy.yml`.
- [ ] **Q96. Who gets the "Extrudle is down" alert, and who runs the failover?** Guess: Daz, by text and email, with the owner's office as the second contact using `docs/failover.md`. Aim: back up within 30 minutes during the day; the floor uses the printed blank logs meanwhile. Update: the uptime monitor and `docs/failover.md`.
- [ ] **Q97. How reliable is the plant's internet, and is there a backup?** Guess: one line, no backup. Add a 4G/5G backup router (about £15–25 a month). If the internet is often down even with that, a server on site becomes the better option. Update: Slice 14.
- [ ] **Q98. How much downtime and data loss is acceptable?** Guess: up to 30 minutes down (paper logs cover it) and a few seconds of data at most (Litestream). If half an hour down costs real money, the next step is Postgres with a managed standby and automatic failover, a change of stack. Update: Slice 14.

### Material categories (Daz, 3 Dec 2026)
- [x] **Q99. Are these the right material categories?** Set by Daz: extruder feed stock (Virgin polymer, PCW flake, Preform regrind, Sheet chip regrind, PCW pellet, Misc regrind), laminates (PE film) and additives (Silicone masterbatch, Silicone bath, Antifog), each its own list (`material_categories.kind`). Capping polymer is gone: Co-Ex polymer is virgin polymer, and goes on the Co-Ex feed by its name. Update: `STANDARD_CATEGORIES` in `db/seeds.rb`, or Master data › Categories. **Answered (the production manager, 21 Dec 2026):** use his names from the PO template (Virgin Polymer, rPET Pellet, rPET Flake, Tray / Trim Regrind, Preform Regrind, Silicone Antiblock, Silicone Emulsion, PE Film for Laminating, Other), plus Misc Regrind and Antifog, and let us edit the list (Slice 16).
- [ ] **Q100. Where do antiblock and colour masterbatch go?** The old list had "Additives and masterbatch" (antiblock, colour, slip); the new additives list doesn't include them. Guess: antiblock is still bought as a masterbatch, so it may need an "Antiblock masterbatch" additive category. Update: Master data › Categories.

### Feedback (Daz, 3 Dec 2026)
Built on the `spec-form-staff-kg` branch:
- Yes/no values show a green tick (nothing when no); a log's yes/no checks are one tick button each.
- Weights are entered and shown in kg only, never tonnes. Prices stay per tonne.
- Small inline forms save as they're typed (trim and scrap, line rates, recipes); full edit forms keep their Save button.
- Customers have no planner colour (the saved colours are kept); jobs are lime unless given their own colour.
- Users › Staff: people with a name and initials and no sign-in, picked from dropdowns for the technicians and the initials on reels and bags loaded.
- Delivery sites: each customer has a list; an order picks one from a dropdown. Sites typed on existing orders were added to their customer's list.
- Spec form: PE is None, PE Lock or PE peelable (specs that had PE became PE Lock); antiblock and anti-fog are tick boxes that ask for a percentage when ticked. Customer product code is off the form.
- Recipes moved from the spec to the job (see Q6).
- [ ] **Q101. Specs that had PE: PE Lock or PE peelable?** Guess: PE Lock, as the migration set. Update: edit any that are peelable.
- [ ] **Q102. Antiblock %: what is it on each spec?** Specs that had antiblock ticked now need the percentage when they're next edited. Update: enter it on each spec.

### Production reports (Daz, 4 Dec 2026)
- [ ] **Q103. When does the day shift start?** Guess: 06:00, so a production day runs 06:00 to 06:00 and night-shift reels count towards the day the shift started. Update: `production_day_starts` in `config/company.yml`.
- [ ] **Q104. Average daily output: over the days a line ran, or every day of the month?** the production manager's sheet mostly divides by the days a line ran, but January, March and September 2026 divide by the days in the month. Guess: days it ran (days with output). Update: `ProductionReport::Month#running_days`.
- [ ] **Q105. kWh per kg: should the crystalliser count towards its line?** Guess: yes, a line's kWh per kg uses every meter on that line (D1 and D1 crystalliser). Update: `Meter#line` for the crystallisers.
- [ ] **Q106. Are the readings the kWh used that day, or the meter's running total?** the production manager's sheet has the kWh used each day, so that's what's entered. Update: if the meters are read as running totals, take the difference from the day before.
- [ ] **Q107. the production manager's January 2026 sheet is dated 2025.** The import used the sheet's name (January 2026) and its totals match his year sheet. Nothing to change unless that's wrong.

### Extruder stops (Daz, 4 Dec 2026)
- **Replaced (Daz, 4 Dec 2026, from the production manager):** "Extruder stopped" is gone; the floor has **Pause job** on a running log instead (the rest of the order goes back in the queue). Breakdowns aren't recorded; the plan catches up with the clock.
- [x] The floor records an extruder stopping (**Extruder stopped**) and restarting (**Running again**). On restart, an unplanned maintenance block of the stop's length goes on the plan after the job that was running and everything after it moves later; the planner lists the week's stops and the jobs now late. So a weekend breakdown shows on Monday's plan.
- [x] **Q108. Should a stop shift the plan while the line is still down?** Guess: no, the plan moves once it's running again (when the length is known); until then the planner shows the line as stopped. Update: `LineStop#restart!`. **Answered (Daz, 4 Dec 2026):** yes, update the plan once it starts again.
- [x] **Q109. Should stops be rounded up to 30 minutes on the plan?** Guess: yes, as every block is in 30-minute slots, so a 7 h 15 m stop takes 7 h 30 m. Update: `LineStop#planned_minutes`. **Answered (Daz, 4 Dec 2026):** rounding to 30 minutes is fine.

### Planner list view (Daz, 4 Dec 2026, from the production manager)
- [x] The planner opens on a **Plan** tab with D1 and D2 side by side, laid out like the production manager's 5.4.1.1 production plan (customer and order number, quantity, micron, width, PE, silicone, antiblock, reel size, additional information and packaging), plus the planned times. Jobs drag within a line or onto the other line. The **Week** tab shows both lines' timelines.
- [x] A job that hasn't started is never planned in the past (a job added on 3 Dec went back to 23 Nov), and a half-hourly job keeps the plan up to now. New jobs go in required-date order.
- [ ] **Q110. How early can a job be planned before it's required?** Guess: up to 7 days before the required date (`plan_days_before_required`), so January's jobs don't fill this week; the line sits idle rather than run them early. Update: `config/company.yml` (blank for no limit).

### Floor flexibility (Daz, 4 Dec 2026, from the production manager)
- [x] The floor sees each line's next 5 days (Floor › Plan for the next 5 days) and can move jobs up or down, e.g. for a quicker changeover. A move that makes a job late asks first; the office sees every move on the planner.
- [x] **Pause job** on a running log: it ends with what's made and the rest goes back in the queue, so a more important job can run.
- [x] New jobs go in as close to their required date as they can still finish by, shunting later jobs.
- [ ] Bags on the Materials tab are recorded by their weight when loaded, not the reel they started at (in progress).

### From the PO template (Slice 16, 21 Dec 2026)
- [x] **Q111. Supplier names the floor uses.** **Answered (the production manager, 21 Dec 2026):** the lads look for Neopet and Esterpet, not Polymers Trading International or Biffa, so suppliers get an optional **Known as** name (`suppliers.known_as`).
- [ ] **Q112. Payment terms: per supplier or per PO?** Guess: each supplier has its usual terms, copied onto each PO and changeable there. Update: `suppliers.payment_terms`, `purchase_orders.payment_terms`.
- [ ] **Q113. What's the off-site store's address, and is "A&K, Low Moor" the site's delivery address?** Guess: two delivery places, our site and one off-site store, both in `config/company.yml`. Update: add more stores as a list if there are several.
- [ ] **Q114. Who hears about a delivery that doesn't match the PO?** Guess: the person who raised the PO, by email, and the PO shows **Query** until someone in the office clears it. Update: add a "purchasing" address in `config/company.yml` to copy someone else in.
- [ ] **Q115. What does "manually managed" mean for categories 6–9?** Guess: no bag labels or bag-by-bag tracking; one lot per delivery and stock corrected by a count. This conflicts with Q51, where additive bags are loaded on the Additives feed and come off stock by the recipe. Update: `MaterialCategory#tracked` (Slice 16e). **For now (Daz, 21 Dec 2026):** they're labelled and scanned like every other bag, as Q51 has it, so nothing changes; ask Stu whether they should be scanned onto logs or only booked in and counted.
- [ ] **Q116. Which address should POs be emailed from?** Guess: a purchasing address on the company's own domain (e.g. purchasing@…), sent through their email provider's SMTP or a sending service, with replies going to whoever sent the PO. Update: `credentials.smtp` and the mailer's `from`.
- [ ] **Q117. How close must a delivery be to count as matching?** Guess: the person unloading decides; the screen shows the PO's units and weight next to what's entered, with the difference. Update: an automatic tolerance (e.g. ±2%) if they'd rather the app decides.
- [ ] **Q118. Two labels per bag: the same label twice?** Guess: yes, one for each side of the bag, the same QR code on both. Built that way (16d): `labels_per_bag: 2` in `config/company.yml`; change it there if he wants one, or different labels for each side.
