class Session < ApplicationRecord
  belongs_to :user

  IDLE_TIMEOUT = Integer(ENV.fetch("SESSION_IDLE_MINUTES", "30")).minutes
  MAX_LIFETIME = Integer(ENV.fetch("SESSION_MAX_HOURS", "12")).hours
  raise ArgumentError, "Session timeouts must be positive" unless IDLE_TIMEOUT.positive? && MAX_LIFETIME.positive?

  scope :expired, -> { where("updated_at <= ? OR created_at <= ?", IDLE_TIMEOUT.ago, MAX_LIFETIME.ago) }

  # updated_at tracks activity. Limit writes on busy screens without ever
  # extending the original sign-in deadline.
  def self.resume(id)
    return if id.blank?

    now = Time.current
    session = joins(:user).merge(User.active).find_by(id:)
    return unless session && session.updated_at > now - IDLE_TIMEOUT && session.created_at > now - MAX_LIFETIME

    return if block_given? && !yield(session.user)

    session.touch(time: now) if session.updated_at <= now - [ 1.minute, IDLE_TIMEOUT / 10 ].min
    session
  end
end
