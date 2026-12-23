# frozen_string_literal: true

# Boots config/application.rb (written by the test) with a stand-in for the initializer of
# thecore_backend_commons that it must follow, reloads the code and prints what became of Post.
require 'bundler/setup'
require 'rails'
require 'json'

ORDER = [] # rubocop:disable Style/MutableConstant

# Stand-in for thecore_backend_commons.
class Commons < Rails::Engine
  initializer 'thecore_backend_commons.default_modules', after: :load_config_initializers do |app|
    app.config.to_prepare { ORDER << 'default_modules' }
  end
end

require_relative 'config/application'
app = Rails.application
app.config.root = __dir__
app.config.eager_load = false
app.config.enable_reloading = true
app.config.logger = Logger.new(nil)
app.initialize!

result = { defaults: ORDER.dup, boot: Post.include?(ConcernPost) }
old = Post
app.reloader.reload!
puts JSON.generate(result.merge(rebuilt: !Post.equal?(old), reloaded: Post.include?(ConcernPost)))
