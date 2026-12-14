require "test_helper"

# GS-18: the ActiveAdmin AI pages render and the feature switch can be edited.
class AdminAiPagesTest < ActionDispatch::IntegrationTest
  def setup
    @admin = users(:one)
    @admin.update_column(:admin, true)
    sign_in_as(@admin)
    @feature = AiFeature.create!(key: "photo_listing", enabled: true, model: "claude-opus-5-5")
    AiCall.create!(feature_key: "photo_listing", model: "claude-opus-5-5", user: @admin, status: :ok,
                   input_tokens: 1200, output_tokens: 300, estimated_cost_usd: 0.0108, latency_ms: 850,
                   stop_reason: "end_turn")
    AiCall.create!(feature_key: "photo_listing", user: @admin, status: :blocked, error_class: "AiService::LimitReached")
  end

  test "AI usage page shows totals per feature" do
    get "/admin/ai_usage"
    assert_response :success
    assert_includes response.body, "photo_listing"
    assert_includes response.body, "1,200"
  end

  test "AI calls and AI features index pages render" do
    get "/admin/ai_calls"
    assert_response :success
    assert_includes response.body, "AiService::LimitReached"

    get "/admin/ai_features"
    assert_response :success
    assert_includes response.body, "photo_listing"
  end

  test "an admin can turn a feature off" do
    patch "/admin/ai_features/#{@feature.id}", params: { ai_feature: { enabled: "0" } }
    assert_response :redirect
    refute @feature.reload.enabled?
  end

  test "non-admins are kept out" do
    sign_in_as(users(:two))
    get "/admin/ai_usage"
    assert_response :redirect
  end
end
