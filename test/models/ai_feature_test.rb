require "test_helper"

# GS-18
class AiFeatureTest < ActiveSupport::TestCase
  def feature(**attrs)
    AiFeature.new({ key: "photo_listing", model: "claude-opus-5-5" }.merge(attrs))
  end

  test "is off by default" do
    refute feature.enabled?
  end

  test "requires a model with a price in config/ai_pricing.yml" do
    assert feature.valid?
    refute feature(model: "claude-made-up").valid?
    refute feature(model: nil).valid?
  end

  test "requires a lowercase key that is unique" do
    refute feature(key: "Photo Listing").valid?
    feature.save!
    refute feature.valid?
  end

  test "rejects negative limits" do
    refute feature(daily_limit_per_user: -1).valid?
  end

  test "daily_limit_for gives trusted users the higher limit" do
    f = feature(daily_limit_per_user: 5, trusted_daily_limit_per_user: 9)
    user = users(:one)

    user.trust_score = AiService::TRUSTED_SCORE - 1
    assert_equal 5, f.daily_limit_for(user)

    user.trust_score = AiService::TRUSTED_SCORE
    assert_equal 9, f.daily_limit_for(user)
  end
end
