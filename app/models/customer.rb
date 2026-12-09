class Customer < ApplicationRecord
  include Deactivatable

  has_many :product_specs, dependent: :restrict_with_error
  has_many :sales_orders, dependent: :restrict_with_error
  has_many :delivery_sites, -> { order(:name) }, dependent: :destroy, inverse_of: :customer

  normalizes :name, with: ->(n) { n.squish }
  normalizes :email, with: ->(e) { e.strip.downcase }
  normalizes :sage_account_ref, with: ->(ref) { ref.strip.upcase.presence }
  normalizes :short_code, with: ->(code) { code.strip.upcase.presence }

  validates :name, presence: true, uniqueness: { case_sensitive: false }
  validates :currency, inclusion: { in: Currency::CODES }
  # Sage 50 account references are up to 8 characters.
  validates :sage_account_ref, length: { maximum: 8 }, uniqueness: { case_sensitive: false }, allow_nil: true
  # Was the planner bar colour for this customer's jobs; no longer shown or
  # used (3 Dec 2026), but kept in case it comes back.
  normalizes :colour, with: ->(c) { c.strip }
  validates :colour, inclusion: { in: JobColour::NAMES }
  validates :sage_tax_code, inclusion: { in: ->(_) { SageExport.tax_codes } }
  validates :short_code, format: { with: /\A[A-Z0-9]{1,6}\z/, message: "can only have letters and numbers, up to 6" }, allow_nil: true

  scope :by_name, -> { order(:name) }
  scope :search, ->(q) { q.present? ? where("name LIKE :q OR contact_name LIKE :q", q: "%#{sanitize_sql_like(q)}%") : all }

  # Words that say what a company is rather than which one, left out of a guessed short code.
  GENERIC_WORDS = %w[ ltd limited plc llp co company inc gmbh sl sa the and uk group holdings international industries
                      packaging products plastics plastic services solutions associates containers thermoforming ].freeze

  # The start of this customer's SKUs: its short code, or one guessed from the name.
  def sku_prefix = short_code.presence || self.class.guess_short_code(name)

  # "KFP Packaging Limited" => "KFP", "Cartwell Ltd" => "CAR", "Northern Falcon Plastics" => "NF",
  # "K & R Associates Ltd" => "KR". The office can change it on the customer.
  def self.guess_short_code(name)
    words = name.to_s.split(/[^A-Za-z0-9]+/).reject(&:empty?)
    return "" if words.empty?

    first = words.first
    return first.upcase if first.match?(/\A[A-Z0-9]{2,5}\z/) # already an acronym, like KFP or QRT

    distinctive = words.reject { GENERIC_WORDS.include?(_1.downcase) }
    distinctive = words if distinctive.empty?
    distinctive.one? ? distinctive.first.first(3).upcase : distinctive.first(3).map { _1[0] }.join.upcase
  end

  def to_s = name
end
