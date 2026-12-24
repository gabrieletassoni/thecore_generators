# frozen_string_literal: true

require 'test_helper'
require 'json'
require 'open3'
require 'tmpdir'
require 'active_support/testing/stream'
require 'generators/thecore/root_action/root_action_generator'
require 'generators/thecore/member_action/member_action_generator'
require 'generators/thecore/collection_action/collection_action_generator'

# The generated actions loaded by the real rails_admin (GEN-081). The whole app, with CanCanCan and
# real users, is the App template's S3 test (THECORE_REAL_INSTALL=1).
module Thecore
  module Generators
    class ActionVisibilityTest < ActiveSupport::TestCase
      include ActiveSupport::Testing::Stream

      KINDS = { 'root' => RootActionGenerator, 'member' => MemberActionGenerator,
                'collection' => CollectionActionGenerator }.freeze
      SCRIPT = File.expand_path('../../support/action_visibility.rb', __dir__)

      setup { @root = Dir.mktmpdir('thecore_generators_action_visibility') }
      teardown { FileUtils.rm_rf(@root) }

      def generate_actions
        KINDS.map do |kind, generator|
          capture(:stdout) { generator.start(["ping_#{kind}"], destination_root: @root) }
          File.join(@root, "config/#{kind}_actions/ping_#{kind}.rb")
        end
      end

      def visibility(paths)
        stdout, stderr, status = Open3.capture3({ 'BUNDLE_GEMFILE' => Bundler.default_gemfile.to_s }, Gem.ruby,
                                                '-rbundler/setup', SCRIPT, *paths)
        assert status.success?, "rails_admin can't load the generated actions:\n#{stderr}"
        JSON.parse(stdout)
      end

      def assert_visibility(expected, paths)
        assert_equal KINDS.keys.to_h { |kind| ["ping_#{kind}", expected] }, visibility(paths)
      end

      test 'GEN-081 rails_admin loads the three actions and shows them only to users authorised for them' do
        assert_visibility({ 'authorized' => true, 'unauthorized' => false, 'narrowed' => true }, generate_actions)
      end

      test 'GEN-081 the commented visible example, uncommented, narrows the action and keeps the authorisation' do
        paths = generate_actions.each do |path|
          content = File.read(path)
          example = content[/^ *# visible do\n.*?^ *# end\n/m]
          File.write(path, content.sub(example, example.gsub(/^( *)# /, '\1')))
        end

        assert_visibility({ 'authorized' => true, 'unauthorized' => false, 'narrowed' => false }, paths)
      end
    end
  end
end
