# GS-18: one row per AI feature. Admins turn a feature on or off, set its model and its per-user
# daily limits here, so changes take effect on the next call without a deploy.
class CreateAiFeatures < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_features do |t|
      t.string :key, null: false
      t.string :description
      t.boolean :enabled, null: false, default: false
      t.string :model, null: false
      t.integer :daily_limit_per_user, null: false, default: 20
      t.integer :trusted_daily_limit_per_user, null: false, default: 50
      t.timestamps
    end
    add_index :ai_features, :key, unique: true
  end
end
