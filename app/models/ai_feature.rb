# GS-18: switches and limits for one AI feature (see AiService). Read fresh on every call, so turning a
# feature off in ActiveAdmin stops its calls immediately.
class AiFeature < ApplicationRecord
  KEY_FORMAT = /\A[a-z][a-z0-9_]*\z/

  validates :key, presence: true, uniqueness: true, format: { with: KEY_FORMAT }
  validates :model, presence: true, inclusion: { in: ->(_) { AiPricing.models }, message: "is not in config/ai_pricing.yml" }
  validates :daily_limit_per_user, :trusted_daily_limit_per_user,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  def self.ransackable_attributes(_auth_object = nil)
    %w[key description enabled model daily_limit_per_user trusted_daily_limit_per_user created_at updated_at]
  end

  def self.ransackable_associations(_auth_object = nil) = []

  # The daily call limit that applies to +user+: the higher one for trusted users.
  def daily_limit_for(user)
    AiService.trusted?(user) ? trusted_daily_limit_per_user : daily_limit_per_user
  end
end
