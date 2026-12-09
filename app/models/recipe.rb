# What share of the film comes from each feed, in basis points adding up to
# 10000. Used to work out how much of each bag a production log used (PLAN.md §4).
#
# The recipe belongs to the job, not the spec (3 Dec 2026): the planner sets
# it on the job (ScheduleBlock#recipe_bp), a log copies it when it starts
# (ProductionRun#recipe_bp) and the floor can change it until it's finished.
# A job without its own recipe uses the last one a log used for that spec,
# else the standard mix with the spec's antiblock and anti-fog as additives
# (Recipe.standard_for, Q51). Working assumption for the standard shares, see
# PLAN.md §11 Q6.
#
#   recipe = Recipe.new(block.recipe_bp)
#   recipe.parse("virgin_coex" => "15", "virgin_mainex" => "50", …)  # => { "virgin_coex" => 1500, … } or nil
#   recipe.errors.full_messages
class Recipe
  include ActiveModel::Model

  FEEDS = MaterialLoad::FEEDS.keys.freeze
  STANDARD_BP = { "virgin_coex" => 1_500, "virgin_mainex" => 5_000, "pcw" => 2_500, "regrind" => 1_000, "additives" => 0 }.freeze

  attr_reader :shares_bp

  # shares_bp nil is the standard recipe.
  def initialize(shares_bp = nil, source: nil, standard: false)
    @standard = standard || shares_bp.blank?
    @shares_bp = shares_bp.blank? ? STANDARD_BP : FEEDS.index_with { shares_bp.to_h.fetch(_1, 0).to_i }
    @source = source
    @input = {}
  end

  # The recipe a new job for this spec starts with: the last one a log used
  # for the same SKU (any revision), else nil (standard).
  def self.last_used_bp(spec)
    return nil unless spec

    ProductionRun.joins(:product_spec).where(product_specs: { code: spec.code })
                 .order(started_at: :desc, id: :desc).pick(:recipe_bp)
  end

  # The standard mix for a spec. Its antiblock and anti-fog percentages go on
  # the Additives feed, taken out of Virgin Main-Ex, so additive bags come off
  # stock without the planner typing a share on every job (Q51).
  def self.standard_for(spec)
    additives_bp = spec ? [ (spec.antiblock_bp if spec.antiblock?), spec.antifog_bp ].compact.sum : 0
    return new if additives_bp.zero?

    additives_bp = [ additives_bp, STANDARD_BP["virgin_mainex"] ].min
    shares = STANDARD_BP.merge("additives" => additives_bp, "virgin_mainex" => STANDARD_BP["virgin_mainex"] - additives_bp)
    new(shares, standard: true, source: "Standard mix, #{DecimalInput.from_scaled_integer(additives_bp, 100)}% additives from the spec")
  end

  def standard? = @standard || shares_bp == STANDARD_BP

  # Where it came from, for the screen: "Standard mix", "Last used for BF-700-250"…
  def description = @source || (standard? ? "Standard mix" : "Own recipe")

  # The percentage shown in the form: what was typed, or the saved share.
  def percent(feed)
    @input.fetch(feed.to_s) { DecimalInput.from_scaled_integer(shares_bp.fetch(feed.to_s), 100) }
  end

  # Takes { "virgin_coex" => "15", … } in percent; blank counts as 0. Returns the
  # shares in basis points if they're valid and add up to 100%, else nil with errors.
  def parse(percentages)
    errors.clear
    @input = FEEDS.index_with { percentages.to_h.fetch(_1, "").to_s.strip }
    shares = @input.to_h do |feed, text|
      [ feed, text.empty? ? 0 : DecimalInput.to_scaled_integer(text, 100, exact: true) ]
    rescue DecimalInput::TooPrecise
      errors.add(:base, "#{MaterialLoad.feed_label(feed)} can have at most 2 decimal places")
      [ feed, nil ]
    rescue DecimalInput::Invalid
      errors.add(:base, "#{MaterialLoad.feed_label(feed)} is not a number")
      [ feed, nil ]
    end
    return if errors.any?

    shares.each { |feed, bp| errors.add(:base, "#{MaterialLoad.feed_label(feed)} must be between 0% and 100%") unless bp.between?(0, 10_000) }
    total = shares.values.sum
    errors.add(:base, "The shares add up to #{DecimalInput.from_scaled_integer(total, 100)}%, not 100%") if errors.empty? && total != 10_000
    shares if errors.empty?
  end

  def self.valid_shares?(shares)
    shares.is_a?(Hash) && shares.keys.sort == FEEDS.sort && shares.values.all? { _1.is_a?(Integer) && _1.between?(0, 10_000) } &&
      shares.values.sum == 10_000
  end
end
