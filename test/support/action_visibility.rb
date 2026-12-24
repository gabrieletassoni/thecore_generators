# frozen_string_literal: true

# Run alone, in its own process (action_visibility_test.rb): loads the action files given as arguments
# with the real rails_admin, the way after_initialize.rb requires them at an app's boot, and prints as
# JSON, for each action, whether RailsAdmin shows it. The suite's own process never loads rails_admin.
require 'rails/all'
require 'rails_admin'
require 'json'

User = Class.new
Other = Class.new
# The one question RailsAdmin's authorization adapter is asked for a link.
Adapter = Struct.new(:allowed) do
  def authorized?(_action, _abstract_model = nil, _object = nil)
    allowed
  end
end
Controller = Struct.new(:authorization_adapter, :current_user)
Account = Struct.new(:admin?)

ARGV.each { |path| load path }

shown = lambda do |name, allowed, admin, object|
  controller = Controller.new(Adapter.new(allowed), Account.new(admin))
  !RailsAdmin::Config::Actions.find(name.to_sym, controller: controller, object: object).nil?
end

print(ARGV.to_h do |path|
  name = File.basename(path, '.rb')
  # `narrowed`: allowed, but not an admin nor on a User, which the templates' commented examples ask.
  [name, { authorized: shown.call(name, true, true, User.new), unauthorized: shown.call(name, false, true, User.new),
           narrowed: shown.call(name, true, false, Other.new) }]
end.to_json)
