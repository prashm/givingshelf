require "test_helper"

# GS-18
class GivingShelf::AiProcessorsTest < ActiveSupport::TestCase
  teardown { GivingShelf::AiProcessors.reset! }

  test "client_for returns one client per provider" do
    client = GivingShelf::AiProcessors.client_for(:anthropic)
    assert_instance_of GivingShelf::AiProcessors::ClaudeAiClient, client
    assert_same client, GivingShelf::AiProcessors.client_for("anthropic")
  end

  test "an unknown provider raises" do
    assert_raises(ArgumentError) { GivingShelf::AiProcessors.client_for(:nope) }
  end

  test "the base client leaves the provider-specific parts to subclasses" do
    base = GivingShelf::AiProcessors::AiClient.new
    assert_raises(NotImplementedError) { base.configured? }
    assert_raises(NotImplementedError) { base.create_message(model: "x") }
  end
end
