# GS-18: calls, tokens and estimated cost per feature per day, last 30 days.
ActiveAdmin.register_page "AI Usage" do
  menu parent: "AI", label: "AI usage"

  content title: "AI usage (last 30 days)" do
    since = 30.days.ago.beginning_of_day
    calls = AiCall.since(since)

    para "Costs are estimates from config/ai_pricing.yml. The Anthropic Console has the actual bill."

    panel "Totals by feature" do
      rows = calls.group(:feature_key).order(:feature_key).pluck(
        :feature_key,
        Arel.sql("COUNT(*)"),
        Arel.sql("COUNT(*) FILTER (WHERE status = 'error')"),
        Arel.sql("COUNT(*) FILTER (WHERE status = 'blocked')"),
        Arel.sql("SUM(input_tokens + cache_read_input_tokens + cache_creation_input_tokens)"),
        Arel.sql("SUM(output_tokens)"),
        Arel.sql("COALESCE(SUM(estimated_cost_usd), 0)")
      )
      table_for rows do
        column("Feature") { |r| r[0] }
        column("Calls") { |r| r[1] }
        column("Errors") { |r| r[2] }
        column("Blocked") { |r| r[3] }
        column("Input tokens") { |r| number_with_delimiter(r[4]) }
        column("Output tokens") { |r| number_with_delimiter(r[5]) }
        column("Est. cost (USD)") { |r| number_to_currency(r[6], precision: 2) }
      end
    end

    panel "By day" do
      rows = calls.group(:feature_key, Arel.sql("DATE(created_at)"))
                  .order(Arel.sql("DATE(created_at) DESC"), :feature_key)
                  .pluck(
                    Arel.sql("DATE(created_at)"),
                    :feature_key,
                    Arel.sql("COUNT(*)"),
                    Arel.sql("SUM(input_tokens + cache_read_input_tokens + cache_creation_input_tokens)"),
                    Arel.sql("SUM(output_tokens)"),
                    Arel.sql("COALESCE(SUM(estimated_cost_usd), 0)")
                  )
      table_for rows do
        column("Day") { |r| r[0] }
        column("Feature") { |r| r[1] }
        column("Calls") { |r| r[2] }
        column("Input tokens") { |r| number_with_delimiter(r[3]) }
        column("Output tokens") { |r| number_with_delimiter(r[4]) }
        column("Est. cost (USD)") { |r| number_to_currency(r[5], precision: 4) }
      end
    end

    panel "Recent calls" do
      table_for AiCall.order(created_at: :desc).limit(25) do
        column(:created_at) { |call| link_to call.created_at, admin_ai_call_path(call) }
        column :feature_key
        column :status
        column :model
        column(:user) { |call| call.user&.email_address }
        column :total_tokens
        column(:stop_reason)
        column(:error_class)
      end
    end
  end
end
