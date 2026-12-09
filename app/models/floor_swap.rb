# A job the floor moved up or down the next few days' plan (Floor::PlanSwap),
# kept so the office can see who changed what, and what it made late.
class FloorSwap < ApplicationRecord
  belongs_to :line
  belongs_to :schedule_block, optional: true
  belongs_to :user, optional: true

  validates :direction, inclusion: { in: %w[ up down ] }
  validates :summary, presence: true

  scope :recent, -> { where(created_at: 7.days.ago..).order(created_at: :desc) }
end
