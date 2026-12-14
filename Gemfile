source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use PostgreSQL as the database for Active Record
gem "pg"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"
# Password strength validation using Dropbox's zxcvbn algorithm
gem "zxcvbn-ruby"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
# gem "image_processing", "~> 1.2"

gem "activerecord-session_store"
gem "rotp"
gem "aws-sdk-s3", require: false
gem "geocoder"
gem "openssl"
# Action Cable's redis adapter still requires redis < 6 (gemspec: >= 4, < 6).
gem "redis", "~> 6.1"
gem "sentry-ruby"
gem "sentry-rails"
# GS-18: official Anthropic SDK; every call goes through AiService
gem "anthropic"
gem "jwt"
gem "stackprof"
gem "active_hash"

# Admin interface
gem "activeadmin"
gem "formtastic"
# Sprockets for ActiveAdmin assets (ActiveAdmin requires Sprockets for SCSS compilation)
gem "sprockets-rails"
gem "sass-rails"

# Sitemap generation for SEO
gem "sitemap_generator"

# Convert string to boolean https://github.com/prodis/wannabe_bool
gem "wannabe_bool"

# Removed shakapacker and react_on_rails - using custom webpack build instead

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false

  # For development email testing [https://github.com/ryanb/letter_opener]
  gem "letter_opener"
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"

  # Language Server Protocol for Ruby [https://github.com/Shopify/ruby-lsp]
  # gem "ruby-lsp", require: false
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
  gem "minitest-mock"
end
