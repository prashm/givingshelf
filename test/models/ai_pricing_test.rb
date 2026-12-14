require "test_helper"

# GS-18
class AiPricingTest < ActiveSupport::TestCase
  test "estimates cost from token counts" do
    # 1M input at $2 + 100k output at $10 + 1M cache reads at $0.10 + 200k cache writes at $2.50
    cost = AiPricing.estimate(model: "claude-sonnet-5-5", input_tokens: 1_000_000, output_tokens: 100_000,
                              cache_read_input_tokens: 1_000_000, cache_creation_input_tokens: 200_000)
    assert_equal BigDecimal("3.6"), cost
  end

  test "returns nil for a model without a price" do
    assert_nil AiPricing.estimate(model: "claude-made-up", input_tokens: 10)
  end

  test "every model has a provider with a client and all four prices" do
    AiPricing.table.each do |model, entry|
      assert_equal %w[cache_read cache_write input output provider], entry.keys.sort, model
      assert GivingShelf::AiProcessors.client_class_for(entry["provider"]), model
    end
  end

  test "provider_for gives the model's provider and rejects an unknown model" do
    assert_equal "anthropic", AiPricing.provider_for("claude-sonnet-5-5")
    assert_raises(ArgumentError) { AiPricing.provider_for("claude-made-up") }
  end
end
