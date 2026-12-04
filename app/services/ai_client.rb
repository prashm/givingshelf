# GS-18: the single way the app calls the Claude API. Every AI feature goes through it:
#
#   AiClient.new(feature: :photo_listing, user: Current.user).create_message(
#     max_tokens: 1024,
#     messages: [ { role: "user", content: "..." } ]
#   )
#
# Before calling, it checks that the feature exists and is enabled (the kill switch) and that the user
# is under their daily limit. Each attempt is logged to ai_calls (status ok / error / blocked) with
# tokens, estimated cost, latency and stop reason.
#
# The model comes from the feature's AiFeature row, never from the caller, so it can be changed in
# ActiveAdmin without a deploy.
#
# Retries: the SDK already retries connection errors, 408/409/429 and 5xx (twice, with backoff), so
# there's no retry layer here. Errors that are still worth retrying later are raised as Unavailable;
# problems with the request itself as BadRequest.
#
# A `refusal` stop reason is not an error: the message is logged and returned, and the caller decides
# what to show.
class AiClient
  class Error < StandardError; end
  # The feature is switched off, or doesn't exist.
  class Disabled < Error; end
  # The user has used up today's calls for this feature.
  class LimitReached < Error; end
  # The API key isn't configured, or the API is rate-limited, overloaded or unreachable. Worth trying
  # again later.
  class Unavailable < Error; end
  # The request was rejected as invalid (400, 404, 413, 422). Retrying the same request won't help.
  class BadRequest < Error; end

  # Users at or above this trust score get the feature's higher daily limit.
  TRUSTED_SCORE = 70

  def self.configured?
    api_key.present?
  end

  # Whether +feature+ can be used right now (key configured and feature enabled). Callers use this to
  # hide AI features instead of showing errors, e.g. in dev and CI where there is no key.
  def self.available?(feature)
    configured? && AiFeature.exists?(key: feature.to_s, enabled: true)
  end

  def self.trusted?(user)
    user.present? && user.trust_score.to_i >= TRUSTED_SCORE
  end

  def self.api_key
    ENV["ANTHROPIC_API_KEY"]
  end

  # One SDK client for the process. The key is passed explicitly so the SDK never falls back to other
  # credential sources (profiles on disk) on a server.
  def self.sdk
    @sdk ||= Anthropic::Client.new(api_key: api_key)
  end

  # +sdk+ is for tests; production uses AiClient.sdk.
  def initialize(feature:, user: nil, group: Current.group, sdk: nil)
    @feature_key = feature.to_s
    @user = user
    @group = group
    @sdk = sdk
  end

  # Calls messages.create with +params+ (everything except model) and returns the Anthropic::Message.
  def create_message(**params)
    raise ArgumentError, "model comes from the AiFeature row; don't pass it" if params.key?(:model)

    feature = AiFeature.find_by(key: @feature_key)
    model = feature&.model
    check_allowed!(feature)

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    begin
      message = (@sdk || self.class.sdk).messages.create(**params, model: model)
    rescue Anthropic::Errors::APIError => e
      log_error(e, model, elapsed_ms(started))
      raise map_error(e), e.message
    end

    log_success(message, model, elapsed_ms(started))
    message
  end

  private

  def check_allowed!(feature)
    unless feature&.enabled?
      log_blocked(feature&.model, "AiClient::Disabled")
      raise Disabled, "AI feature #{@feature_key} is #{feature ? 'turned off' : 'not set up'}"
    end

    unless self.class.configured?
      log_blocked(feature.model, "AiClient::Unavailable")
      raise Unavailable, "ANTHROPIC_API_KEY is not configured"
    end

    return unless @user

    limit = feature.daily_limit_for(@user)
    used = AiCall.for_feature(@feature_key).counted_toward_limit
                 .where(user: @user).since(Time.current.beginning_of_day).count
    return if used < limit

    log_blocked(feature.model, "AiClient::LimitReached")
    raise LimitReached, "Daily limit of #{limit} reached for #{@feature_key}"
  end

  # Most specific first: OverloadedError and GatewayTimeoutError are InternalServerError subclasses,
  # and APITimeoutError is an APIConnectionError subclass.
  def map_error(error)
    case error
    when Anthropic::Errors::RateLimitError,
         Anthropic::Errors::InternalServerError,
         Anthropic::Errors::APIConnectionError,
         Anthropic::Errors::RequestTimeoutError,
         Anthropic::Errors::ConflictError
      Unavailable
    when Anthropic::Errors::BadRequestError,
         Anthropic::Errors::NotFoundError,
         Anthropic::Errors::ContentTooLargeError,
         Anthropic::Errors::UnprocessableEntityError
      BadRequest
    else
      # 401/402/403 and anything unexpected: a setup problem, not something the caller can fix.
      Error
    end
  end

  def log_success(message, model, latency_ms)
    usage = message.usage
    tokens = {
      input_tokens: usage.input_tokens.to_i,
      output_tokens: usage.output_tokens.to_i,
      cache_read_input_tokens: usage.cache_read_input_tokens.to_i,
      cache_creation_input_tokens: usage.cache_creation_input_tokens.to_i
    }
    log!(
      status: :ok,
      model: model,
      latency_ms: latency_ms,
      stop_reason: message.stop_reason&.to_s,
      estimated_cost_usd: AiPricing.estimate(model: model, **tokens),
      **tokens
    )
  end

  def log_error(error, model, latency_ms)
    error_class = error.class.name
    code = error.error_code if error.respond_to?(:error_code)
    # Name the cause, unless the SDK's class already does (e.g. EnforcedSpendLimitReachedError).
    error_class = "#{error_class}(#{code})" if code && !error_class.include?(code.to_s.camelize)
    request_id = error.headers&.[]("request-id") if error.respond_to?(:headers)
    log!(status: :error, model: model, latency_ms: latency_ms, error_class: error_class, request_id: request_id)
  end

  def log_blocked(model, reason)
    log!(status: :blocked, model: model, error_class: reason)
  end

  def log!(**attributes)
    AiCall.create!(feature_key: @feature_key, user: @user, community_group: @group, **attributes)
  end

  def elapsed_ms(started)
    ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
  end
end
