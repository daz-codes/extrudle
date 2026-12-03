# Colours for job bars on the planner timeline: lime unless a job (schedule
# block) has its own colour. Customers don't have colours any more (3 Dec 2026),
# but customers.colour is kept, with what was chosen, in case they come back. Lemon
# and lime are ordinary choices; urgent jobs are marked with a black double border
# (PlannerHelper#urgent_border), not by colour.
# The swatches themselves live in app/assets/tailwind/application.css
# (.job-colour-<name>); views never use raw hex.
module JobColour
  # In picker order: a 3 x 4 grid, one family per row (greens, yellows, reds, darks).
  NAMES = %w[
    lime pistachio avocado
    lemon banana mango
    mandarin cherry raspberry
    blackcurrant blueberry chocolate
  ].freeze

  DEFAULT = "lime"

  # Bars dark enough to need white text.
  DARK = %w[ avocado cherry blackcurrant blueberry chocolate ].freeze

  def self.for(block)
    block.colour.presence || DEFAULT
  end

  def self.css_class(name) = "job-colour-#{name}"

  def self.label(name) = name.to_s.humanize
end
