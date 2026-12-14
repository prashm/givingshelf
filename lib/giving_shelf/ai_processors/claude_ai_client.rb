# GS-18: the Anthropic (Claude) client.
#
# Retries: the SDK already retries connection errors, 408/409/429 and 5xx (twice, with backoff), so
# there's no retry layer here. What's still failing after that is raised as Unavailable when worth
# retrying later, or BadRequest when the request itself is the problem.
module GivingShelf
  module AiProcessors
    class ClaudeAiClient < AiClient
      # +sdk+ is for tests; by default one Anthropic::Client is built on first use.
      def initialize(sdk: nil)
        @sdk = sdk
      end

      def configured?
        api_key.present?
      end

      def usage_for(message)
        usage = message.usage
        {
          input_tokens: usage.input_tokens.to_i,
          output_tokens: usage.output_tokens.to_i,
          cache_read_input_tokens: usage.cache_read_input_tokens.to_i,
          cache_creation_input_tokens: usage.cache_creation_input_tokens.to_i
        }
      end

      def stop_reason_for(message)
        message.stop_reason&.to_s
      end

      private

      def api_key
        ENV["ANTHROPIC_API_KEY"]
      end

      # The key is passed explicitly so the SDK never falls back to other credential sources (profiles
      # on disk) on a server.
      def sdk
        @sdk ||= Anthropic::Client.new(api_key: api_key)
      end

      def request_message(model:, **params)
        sdk.messages.create(**params, model: model)
      end

      def provider_errors
        [ Anthropic::Errors::APIError ]
      end

      # Most specific first: OverloadedError and GatewayTimeoutError are InternalServerError subclasses,
      # and APITimeoutError is an APIConnectionError subclass.
      def error_class_for(error)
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
          # 401/402/403 and anything unexpected.
          Error
        end
      end

      # Names the cause, unless the SDK's class already does (e.g. EnforcedSpendLimitReachedError).
      def provider_error_name(error)
        name = error.class.name
        code = error.error_code if error.respond_to?(:error_code)
        code && !name.include?(code.to_s.camelize) ? "#{name}(#{code})" : name
      end

      def request_id_for(error)
        error.headers&.[]("request-id") if error.respond_to?(:headers)
      end
    end
  end
end
