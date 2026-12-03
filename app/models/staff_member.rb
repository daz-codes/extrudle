# Someone on the staff list: a name and initials, no sign-in (3 Dec 2026).
# Log forms pick the technician (by name) or the initials (reels, bags loaded)
# from this list; the log keeps the text, so renaming or deactivating someone
# never changes what was recorded.
class StaffMember < ApplicationRecord
  include Deactivatable

  normalizes :name, with: ->(name) { name.squish }
  normalizes :initials, with: ->(initials) { initials.gsub(/[^[:alpha:]]/, "").upcase }

  validates :name, presence: true
  validates :initials, presence: true, length: { maximum: 4 }, uniqueness: { message: "are already someone else's" }

  scope :by_name, -> { order(:name) }

  def to_s = name

  # Options for an initials dropdown: [["DH · Dave Hirst", "DH"], …], keeping
  # a value already on the form that isn't on the list (or isn't active).
  def self.initials_options(current = nil)
    options = active.by_name.map { [ "#{_1.initials} · #{_1.name}", _1.initials ] }
    keep(options, current)
  end

  # Options for a technician dropdown, by name.
  def self.name_options(current = nil)
    keep(active.by_name.map { [ _1.name, _1.name ] }, current)
  end

  def self.keep(options, current)
    return options if current.blank? || options.any? { _1.last == current }
    options + [ [ current, current ] ]
  end
  private_class_method :keep
end
