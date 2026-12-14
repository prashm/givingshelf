# GS-18: one attempted model call, logged by AiService whether it succeeded, failed or was blocked.
class AiCall < ApplicationRecord
  belongs_to :user, optional: true
  belongs_to :community_group, optional: true

  enum :status, { ok: "ok", error: "error", blocked: "blocked" }, prefix: true, validate: true

  validates :feature_key, presence: true

  scope :for_feature, ->(key) { where(feature_key: key.to_s) }
  scope :since, ->(time) { where(created_at: time..) }
  # Calls that count against a user's daily limit: attempts that reached (or tried to reach) the API.
  scope :counted_toward_limit, -> { where(status: %w[ok error]) }

  def self.ransackable_attributes(_auth_object = nil)
    %w[feature_key model user_id community_group_id status stop_reason error_class created_at]
  end

  def self.ransackable_associations(_auth_object = nil)
    %w[user community_group]
  end

  def total_tokens
    input_tokens + output_tokens + cache_read_input_tokens + cache_creation_input_tokens
  end
end
