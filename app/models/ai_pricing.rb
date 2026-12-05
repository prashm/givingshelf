# GS-18: per-model prices from config/ai_pricing.yml, for estimating the cost of a call.
module AiPricing
  PER_MILLION = 1_000_000

  def self.table
    @table ||= YAML.load_file(Rails.root.join("config/ai_pricing.yml")).transform_values(&:freeze).freeze
  end

  def self.models
    table.keys
  end

  # Estimated USD cost for the given token counts, or nil for a model with no price.
  def self.estimate(model:, input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0)
    prices = table[model.to_s]
    return nil unless prices

    cost = input_tokens * prices.fetch("input") +
           output_tokens * prices.fetch("output") +
           cache_read_input_tokens * prices.fetch("cache_read") +
           cache_creation_input_tokens * prices.fetch("cache_write")
    (cost.to_d / PER_MILLION).round(6)
  end
end
