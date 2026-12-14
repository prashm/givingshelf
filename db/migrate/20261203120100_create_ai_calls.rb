# GS-18: usage log, one row per attempted model call (including blocked and failed ones). Raw token
# counts are kept so cost can be recalculated if prices change.
class CreateAiCalls < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_calls do |t|
      t.string :feature_key, null: false
      t.string :model
      t.references :user, foreign_key: { on_delete: :nullify }
      t.references :community_group, foreign_key: { on_delete: :nullify }
      t.string :status, null: false
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.integer :cache_read_input_tokens, null: false, default: 0
      t.integer :cache_creation_input_tokens, null: false, default: 0
      t.decimal :estimated_cost_usd, precision: 12, scale: 6
      t.integer :latency_ms
      t.string :stop_reason
      t.string :error_class
      t.string :request_id
      t.timestamps
    end
    add_index :ai_calls, [ :feature_key, :created_at ]
    add_index :ai_calls, [ :user_id, :feature_key, :created_at ]
  end
end
