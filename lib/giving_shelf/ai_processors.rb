# GS-18: provider clients for AI calls. AiService picks one per call from the AiFeature's model;
# features never use a client directly.
#
# Every error a client raises is an AiProcessors::Error, so callers can rescue that one class
# (AiService::Disabled and AiService::LimitReached are subclasses too).
module GivingShelf
  module AiProcessors
    class Error < StandardError
      # The provider's own error class (with its error code, if it has one) and request id, for ai_calls.
      attr_reader :provider_error, :request_id

      def initialize(message = nil, provider_error: nil, request_id: nil)
        super(message)
        @provider_error = provider_error
        @request_id = request_id
      end
    end

    # The provider isn't configured, or is rate-limited, overloaded or unreachable. Worth trying again
    # later.
    class Unavailable < Error; end

    # The provider rejected the request as invalid. Retrying the same request won't help.
    class BadRequest < Error; end

    # Provider name (the `provider` of a model in config/ai_pricing.yml) => client class name.
    CLIENTS = {
      "anthropic" => "GivingShelf::AiProcessors::ClaudeAiClient"
    }.freeze

    @clients = Concurrent::Map.new

    # The client for +provider+. One per provider per process, created on first use: SDK clients are
    # thread-safe and keep a connection pool, so they're worth reusing.
    def self.client_for(provider)
      @clients.compute_if_absent(provider.to_s) { client_class_for(provider).new }
    end

    def self.client_class_for(provider)
      CLIENTS.fetch(provider.to_s) { raise ArgumentError, "no AI client for provider #{provider.inspect}" }.constantize
    end

    # For tests.
    def self.reset!
      @clients.clear
    end
  end
end
