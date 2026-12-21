class Supplier < ApplicationRecord
  include Deactivatable

  has_many :materials, dependent: :restrict_with_error
  has_many :purchase_orders, dependent: :restrict_with_error

  normalizes :name, with: ->(n) { n.squish }
  # The name the floor knows them by, when it isn't the company name (e.g. Neopet
  # for Polymers Trading International AG). Blank if it's the same.
  normalizes :known_as, with: ->(n) { n.squish.presence }
  normalizes :email, :second_email, with: ->(e) { e.strip.downcase.presence }
  # Their usual terms ("30 days end of month"), copied onto each new PO (Q112).
  normalizes :payment_terms, with: ->(t) { t.squish.presence }
  normalizes :incoterm, with: ->(i) { i.strip.upcase.presence }
  # Their Sage purchase ledger account (the "PL Code", e.g. S.X001).
  normalizes :sage_account_ref, with: ->(r) { r.strip.upcase.presence }

  validates :name, presence: true, uniqueness: { case_sensitive: false }
  validates :currency, inclusion: { in: Currency::CODES }
  validates :incoterm, inclusion: { in: Currency::INCOTERMS }, allow_nil: true

  # By the name people use, so Neopet sorts under N.
  scope :by_name, -> { order(Arel.sql("COALESCE(suppliers.known_as, suppliers.name) COLLATE NOCASE"), :name) }
  scope :search, ->(q) { q.present? ? where("name LIKE :q OR known_as LIKE :q OR country LIKE :q OR contact_name LIKE :q", q: "%#{sanitize_sql_like(q)}%") : all }

  # "Neopet · Polymers Trading International AG", or just the name. For screens
  # and pickers; POs, the PDF and Sage use the company name.
  def display_name = [ known_as, name ].compact.join(" · ")

  # Where POs are emailed: one or two addresses (Slice 16).
  def emails = [ email, second_email ].compact_blank.uniq

  def to_s = display_name
end
