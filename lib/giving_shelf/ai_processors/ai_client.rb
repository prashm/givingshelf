# GS-18: base class for a provider's client. It holds the handling every provider shares:
# turning the provider's errors into AiProcessors errors. Subclasses supply the provider-specific
# parts (see ClaudeAiClient).
#
# Clients only talk to the provider. Feature switches, limits and usage logging live in AiService.
module GivingShelf
  module AiProcessors
    class AiClient
      # Whether the client has what it needs to call the provider (e.g. an API key).
      def configured?
        raise NotImplementedError
      end

      # Sends one message request for +model+ and returns the provider's own response object, so
      # callers can use provider-specific output (tool use, content blocks). Provider errors are
      # raised as AiProcessors::Unavailable, BadRequest or Error.
      def create_message(model:, **params)
        request_message(model: model, **params)
      rescue *provider_errors => e
        raise error_class_for(e).new(e.message, provider_error: provider_error_name(e), request_id: request_id_for(e))
      end

      # Token counts from a response: input_tokens, output_tokens, cache_read_input_tokens,
      # cache_creation_input_tokens.
      def usage_for(response)
        raise NotImplementedError
      end

      # Why the model stopped, as a string (e.g. "end_turn", "refusal").
      def stop_reason_for(response)
        raise NotImplementedError
      end

      private

      def request_message(model:, **params)
        raise NotImplementedError
      end

      # The provider SDK's error classes to translate.
      def provider_errors
        []
      end

      # Which AiProcessors error a provider error becomes. Anything not known to be retryable or a bad
      # request is a setup problem the caller can't fix.
      def error_class_for(_error)
        Error
      end

      def provider_error_name(error)
        error.class.name
      end

      def request_id_for(_error)
        nil
      end
    end
  end
end
