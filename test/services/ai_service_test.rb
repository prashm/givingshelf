require "test_helper"

# GS-18. Runs through the real ClaudeAiClient with its SDK replaced by FakeSdk: no test makes a real
# API call.
class AiServiceTest < ActiveSupport::TestCase
  Usage = Struct.new(:input_tokens, :output_tokens, :cache_read_input_tokens, :cache_creation_input_tokens, keyword_init: true)
  Message = Struct.new(:usage, :stop_reason, :model, :content, keyword_init: true)

  # Stands in for Anthropic::Client: client.messages.create(**params).
  class FakeSdk
    attr_reader :calls

    def initialize(response: nil, error: nil)
      @response = response
      @error = error
      @calls = []
    end

    def messages = self

    def create(**params)
      @calls << params
      raise @error if @error
      @response
    end
  end

  PARAMS = { max_tokens: 256, messages: [ { role: "user", content: "Hi" } ] }.freeze

  def setup
    @previous_key = ENV["ANTHROPIC_API_KEY"]
    ENV["ANTHROPIC_API_KEY"] = "test-key"
    GivingShelf::AiProcessors.reset!
    @user = users(:one)
    @user.update_column(:trust_score, 10)
    @group = community_groups(:one)
    @feature = AiFeature.create!(key: "test_feature", enabled: true, model: "claude-opus-5-5",
                                 daily_limit_per_user: 2, trusted_daily_limit_per_user: 4)
  end

  def teardown
    ENV["ANTHROPIC_API_KEY"] = @previous_key
    GivingShelf::AiProcessors.reset!
  end

  def fake_message(stop_reason: :end_turn, input: 1000, output: 500, cache_read: 2000, cache_write: 100)
    Message.new(
      usage: Usage.new(input_tokens: input, output_tokens: output,
                       cache_read_input_tokens: cache_read, cache_creation_input_tokens: cache_write),
      stop_reason: stop_reason, model: :"claude-opus-5-5", content: []
    )
  end

  def claude(sdk)
    GivingShelf::AiProcessors::ClaudeAiClient.new(sdk: sdk)
  end

  def client(sdk, user: @user)
    AiService.new(feature: :test_feature, user: user, group: @group, client: claude(sdk))
  end

  def api_error(status, type, error_code: nil)
    body = { error: { type: type, message: "#{type} happened" } }
    body[:error][:details] = { error_code: error_code } if error_code
    Anthropic::Errors::APIStatusError.for(
      url: URI("https://api.anthropic.com/v1/messages"), status: status,
      headers: { "request-id" => "req_test" }, body: body, request: nil, response: nil
    )
  end

  # --- success ---

  test "a successful call uses the feature's model and logs tokens, cost, latency and stop reason" do
    sdk = FakeSdk.new(response: fake_message)

    result = client(sdk).create_message(**PARAMS)

    assert_equal :end_turn, result.stop_reason
    assert_equal [ PARAMS.merge(model: "claude-opus-5-5") ], sdk.calls
    call = AiCall.last
    assert call.status_ok?
    assert_equal "test_feature", call.feature_key
    assert_equal "claude-opus-5-5", call.model
    assert_equal @user, call.user
    assert_equal @group, call.community_group
    assert_equal [ 1000, 500, 2000, 100 ],
                 [ call.input_tokens, call.output_tokens, call.cache_read_input_tokens, call.cache_creation_input_tokens ]
    # 1000*4 + 500*20 + 2000*0.20 + 100*5 = 14_900 per million
    assert_equal BigDecimal("0.0149"), call.estimated_cost_usd
    assert_equal "end_turn", call.stop_reason
    assert_operator call.latency_ms, :>=, 0
  end

  test "a refusal is logged and returned to the caller, not raised" do
    sdk = FakeSdk.new(response: fake_message(stop_reason: :refusal))

    result = client(sdk).create_message(**PARAMS)

    assert_equal :refusal, result.stop_reason
    assert AiCall.last.status_ok?
    assert_equal "refusal", AiCall.last.stop_reason
  end

  test "callers cannot choose the model" do
    assert_raises(ArgumentError) { client(FakeSdk.new(response: fake_message)).create_message(**PARAMS, model: "claude-haiku-5-5") }
    assert_equal 0, AiCall.count
  end

  test "a call without a user is allowed and not limited" do
    sdk = FakeSdk.new(response: fake_message)
    3.times { client(sdk, user: nil).create_message(**PARAMS) }
    assert_equal 3, sdk.calls.size
  end

  # --- feature flag ---

  test "a disabled feature is blocked and logged without calling the API" do
    @feature.update!(enabled: false)
    sdk = FakeSdk.new(response: fake_message)

    assert_raises(AiService::Disabled) { client(sdk).create_message(**PARAMS) }

    assert_empty sdk.calls
    assert AiCall.last.status_blocked?
    assert_equal "AiService::Disabled", AiCall.last.error_class
  end

  test "turning a feature off stops the very next call" do
    sdk = FakeSdk.new(response: fake_message)
    ai = client(sdk)
    ai.create_message(**PARAMS)

    @feature.update!(enabled: false)

    assert_raises(AiService::Disabled) { ai.create_message(**PARAMS) }
    assert_equal 1, sdk.calls.size
  end

  test "an unknown feature is blocked" do
    sdk = FakeSdk.new(response: fake_message)
    assert_raises(AiService::Disabled) do
      AiService.new(feature: :no_such_feature, user: @user, client: claude(sdk)).create_message(**PARAMS)
    end
    assert_empty sdk.calls
    assert_equal "no_such_feature", AiCall.last.feature_key
  end

  # --- daily limit ---

  test "the daily limit blocks calls once reached" do
    sdk = FakeSdk.new(response: fake_message)
    2.times { client(sdk).create_message(**PARAMS) }

    assert_raises(AiService::LimitReached) { client(sdk).create_message(**PARAMS) }

    assert_equal 2, sdk.calls.size
    assert AiCall.last.status_blocked?
    assert_equal "AiService::LimitReached", AiCall.last.error_class
  end

  test "failed calls count toward the limit, blocked calls and earlier days do not" do
    AiCall.create!(feature_key: "test_feature", user: @user, status: :ok, created_at: 1.day.ago)
    AiCall.create!(feature_key: "test_feature", user: @user, status: :blocked)
    AiCall.create!(feature_key: "other_feature", user: @user, status: :ok)
    AiCall.create!(feature_key: "test_feature", user: @user, status: :error)
    sdk = FakeSdk.new(response: fake_message)

    client(sdk).create_message(**PARAMS)
    assert_raises(AiService::LimitReached) { client(sdk).create_message(**PARAMS) }
  end

  test "limits are per user" do
    sdk = FakeSdk.new(response: fake_message)
    2.times { client(sdk).create_message(**PARAMS) }

    client(sdk, user: users(:two)).create_message(**PARAMS)
    assert_equal 3, sdk.calls.size
  end

  test "trusted users get the higher limit" do
    @user.update_column(:trust_score, AiService::TRUSTED_SCORE)
    sdk = FakeSdk.new(response: fake_message)

    4.times { client(sdk).create_message(**PARAMS) }
    assert_raises(AiService::LimitReached) { client(sdk).create_message(**PARAMS) }
    assert_equal 4, sdk.calls.size
  end

  # --- errors ---

  test "a reached spend limit (a 429) raises Unavailable and is logged with its cause and request id" do
    sdk = FakeSdk.new(error: api_error(429, "rate_limit_error", error_code: "enforced_spend_limit_reached"))

    assert_raises(GivingShelf::AiProcessors::Unavailable) { client(sdk).create_message(**PARAMS) }

    call = AiCall.last
    assert call.status_error?
    assert_equal "Anthropic::Models::EnforcedSpendLimitReachedError", call.error_class
    assert_equal "req_test", call.request_id
    assert_equal "claude-opus-5-5", call.model
  end

  test "rate limit errors raise Unavailable" do
    sdk = FakeSdk.new(error: api_error(429, "rate_limit_error"))

    assert_raises(GivingShelf::AiProcessors::Unavailable) { client(sdk).create_message(**PARAMS) }
    assert_equal "Anthropic::Errors::RateLimitError", AiCall.last.error_class
  end

  test "overloaded and server errors raise Unavailable" do
    [ [ 529, "overloaded_error" ], [ 500, "api_error" ] ].each do |status, type|
      assert_raises(GivingShelf::AiProcessors::Unavailable) { client(FakeSdk.new(error: api_error(status, type))).create_message(**PARAMS) }
    end
    assert_equal %w[Anthropic::Errors::OverloadedError Anthropic::Errors::InternalServerError],
                 AiCall.order(:id).last(2).map(&:error_class)
  end

  test "connection errors and timeouts raise Unavailable" do
    url = URI("https://api.anthropic.com/v1/messages")
    [ Anthropic::Errors::APIConnectionError.new(url: url), Anthropic::Errors::APITimeoutError.new(url: url) ].each do |error|
      assert_raises(GivingShelf::AiProcessors::Unavailable) { client(FakeSdk.new(error: error)).create_message(**PARAMS) }
    end
    assert AiCall.last.status_error?
  end

  test "invalid requests raise BadRequest" do
    sdk = FakeSdk.new(error: api_error(400, "invalid_request_error"))

    assert_raises(GivingShelf::AiProcessors::BadRequest) { client(sdk).create_message(**PARAMS) }
    assert_equal "Anthropic::Errors::BadRequestError", AiCall.last.error_class
  end

  test "authentication errors raise the general AiProcessors::Error" do
    sdk = FakeSdk.new(error: api_error(401, "authentication_error"))

    error = assert_raises(GivingShelf::AiProcessors::Error) { client(sdk).create_message(**PARAMS) }
    refute_kind_of GivingShelf::AiProcessors::Unavailable, error
    refute_kind_of GivingShelf::AiProcessors::BadRequest, error
  end

  # --- missing API key ---

  test "without an API key features are unavailable and calls are blocked" do
    ENV.delete("ANTHROPIC_API_KEY")
    sdk = FakeSdk.new(response: fake_message)

    refute AiService.available?(:test_feature)
    assert_raises(GivingShelf::AiProcessors::Unavailable) { client(sdk).create_message(**PARAMS) }
    assert_empty sdk.calls
    assert AiCall.last.status_blocked?
  end

  test "available? needs both the key and an enabled feature" do
    assert AiService.available?(:test_feature)
    refute AiService.available?(:no_such_feature)
    @feature.update!(enabled: false)
    refute AiService.available?(:test_feature)
  end

  test "a blocked call with no key is logged as Unavailable" do
    ENV.delete("ANTHROPIC_API_KEY")
    assert_raises(GivingShelf::AiProcessors::Unavailable) { client(FakeSdk.new(response: fake_message)).create_message(**PARAMS) }
    assert_equal "GivingShelf::AiProcessors::Unavailable", AiCall.last.error_class
  end

  test "every error, including Disabled and LimitReached, can be rescued as AiProcessors::Error" do
    assert_operator AiService::Disabled, :<, GivingShelf::AiProcessors::Error
    assert_operator AiService::LimitReached, :<, GivingShelf::AiProcessors::Error
  end

  test "the client comes from the provider of the feature's model" do
    assert_instance_of GivingShelf::AiProcessors::ClaudeAiClient, AiService.client_for("claude-opus-5-5")
    assert_same AiService.client_for("claude-opus-5-5"), AiService.client_for("claude-haiku-5-5")
  end
end
