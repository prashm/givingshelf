# GS-18: switch AI features on or off and set their model and daily limits. Changes apply to the next
# call, with no deploy.
ActiveAdmin.register AiFeature do
  menu parent: "AI", label: "AI features"
  permit_params :key, :description, :enabled, :model, :daily_limit_per_user, :trusted_daily_limit_per_user

  index do
    selectable_column
    id_column
    column :key
    column :enabled
    column :model
    column :daily_limit_per_user
    column("Trusted limit") { |feature| feature.trusted_daily_limit_per_user }
    column("Calls today") { |feature| AiCall.for_feature(feature.key).since(Time.current.beginning_of_day).count }
    column :updated_at
    actions
  end

  filter :key
  filter :enabled
  filter :model

  form do |f|
    f.semantic_errors
    f.inputs do
      f.input :key, hint: "Lowercase identifier used in code, e.g. photo_listing"
      f.input :description
      f.input :enabled, hint: "Turning this off stops the feature's calls immediately"
      f.input :model, as: :select, collection: AiPricing.models, include_blank: false
      f.input :daily_limit_per_user
      f.input :trusted_daily_limit_per_user,
              hint: "For users with a trust score of #{AiService::TRUSTED_SCORE} or more"
    end
    f.actions
  end
end
