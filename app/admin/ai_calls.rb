# GS-18: read-only log of every attempted AI call, written by AiService.
ActiveAdmin.register AiCall do
  menu parent: "AI", label: "AI calls"
  actions :index, :show
  config.sort_order = "created_at_desc"

  index do
    id_column
    column :created_at
    column :feature_key
    column :status
    column :model
    column :user
    column :input_tokens
    column :output_tokens
    column("Cache read") { |call| call.cache_read_input_tokens }
    column("Cache write") { |call| call.cache_creation_input_tokens }
    column("Cost (USD)") { |call| call.estimated_cost_usd && number_to_currency(call.estimated_cost_usd, precision: 4) }
    column("Latency (ms)") { |call| call.latency_ms }
    column :stop_reason
    column :error_class
  end

  filter :feature_key
  filter :status, as: :select, collection: -> { AiCall.statuses.keys }
  filter :model
  filter :stop_reason
  filter :error_class
  filter :created_at
end
