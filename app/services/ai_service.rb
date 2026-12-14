# GS-18: the single way the app calls an AI model. Every AI feature goes through it:
#
#   AiService.new(feature: :photo_listing, user: Current.user).create_message(
#     max_tokens: 1024,
#     messages: [ { role: "user", content: "..." } ]
#   )
#
# Before calling, it checks that the feature exists and is enabled (the kill switch), that its
# provider is configured and that the user is under their daily limit. Each attempt is logged to
# ai_calls (status ok / error / blocked) with tokens, estimated cost, latency and stop reason.
#
# The model comes from the feature's AiFeature row, never from the caller, so it can be changed in
# ActiveAdmin without a deploy. The model's provider (config/ai_pricing.yml) picks the client in
# GivingShelf::AiProcessors, and the provider's own response is returned (an Anthropic::Message for
# Claude).
#
# Errors are all GivingShelf::AiProcessors::Error: Disabled, LimitReached, Unavailable (try again
# later) or BadRequest. A `refusal` stop reason is not an error: the message is logged and returned,
# and the caller decides what to show.
class AiService
  # The feature is switched off, or doesn't exist.
  class Disabled < GivingShelf::AiProcessors::Error; end
  # The user has used up today's calls for this feature.
  class LimitReached < GivingShelf::AiProcessors::Error; end

  # Users at or above this trust score get the feature's higher daily limit.
  TRUSTED_SCORE = 70

  # Whether +feature+ can be used right now (enabled, and its provider configured). Callers use this
  # to hide AI features instead of showing errors, e.g. in dev and CI where there is no key.
  def self.available?(feature)
    ai_feature = AiFeature.find_by(key: feature.to_s, enabled: true)
    ai_feature.present? && client_for(ai_feature.model).configured?
  end

  def self.trusted?(user)
    user.present? && user.trust_score.to_i >= TRUSTED_SCORE
  end

  def self.client_for(model)
    GivingShelf::AiProcessors.client_for(AiPricing.provider_for(model))
  end

  # +client+ is for tests; by default the client comes from the feature's model.
  def initialize(feature:, user: nil, group: Current.group, client: nil)
    @feature_key = feature.to_s
    @user = user
    @group = group
    @client = client
  end

  # Sends a message request with +params+ (everything except model) and returns the provider's
  # response.
  def create_message(**params)
    raise ArgumentError, "model comes from the AiFeature row; don't pass it" if params.key?(:model)

    feature = AiFeature.find_by(key: @feature_key)
    model = feature&.model
    client = check_allowed!(feature)

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    begin
      response = client.create_message(model: model, **params)
    rescue GivingShelf::AiProcessors::Error => e
      log!(status: :error, model: model, latency_ms: elapsed_ms(started),
           error_class: e.provider_error || e.class.name, request_id: e.request_id)
      raise
    end

    log_success(client, response, model, elapsed_ms(started))
    response
  end

  private

  # Returns the client to use, or logs a blocked call and raises.
  def check_allowed!(feature)
    unless feature&.enabled?
      log_blocked(feature&.model, Disabled)
      raise Disabled, "AI feature #{@feature_key} is #{feature ? 'turned off' : 'not set up'}"
    end

    client = @client || self.class.client_for(feature.model)
    unless client.configured?
      log_blocked(feature.model, GivingShelf::AiProcessors::Unavailable)
      raise GivingShelf::AiProcessors::Unavailable, "#{client.class.name.demodulize} is not configured"
    end

    check_limit!(feature)
    client
  end

  def check_limit!(feature)
    return unless @user

    limit = feature.daily_limit_for(@user)
    used = AiCall.for_feature(@feature_key).counted_toward_limit
                 .where(user: @user).since(Time.current.beginning_of_day).count
    return if used < limit

    log_blocked(feature.model, LimitReached)
    raise LimitReached, "Daily limit of #{limit} reached for #{@feature_key}"
  end

  def log_success(client, response, model, latency_ms)
    tokens = client.usage_for(response)
    log!(
      status: :ok,
      model: model,
      latency_ms: latency_ms,
      stop_reason: client.stop_reason_for(response),
      estimated_cost_usd: AiPricing.estimate(model: model, **tokens),
      **tokens
    )
  end

  def log_blocked(model, error_class)
    log!(status: :blocked, model: model, error_class: error_class.name)
  end

  def log!(**attributes)
    AiCall.create!(feature_key: @feature_key, user: @user, community_group: @group, **attributes)
  end

  def elapsed_ms(started)
    ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
  end
end
