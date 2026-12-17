class Participant < ApplicationRecord
  PRESENCE_TIMEOUT = 45.seconds

  belongs_to :board, touch: true

  validates :user_token, presence: true

  scope :online, -> { where.not(user_name: nil).where(last_seen_at: PRESENCE_TIMEOUT.ago..) }

  def online?
    last_seen_at.present? && last_seen_at >= PRESENCE_TIMEOUT.ago
  end
end
