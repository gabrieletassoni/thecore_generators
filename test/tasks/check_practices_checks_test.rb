# frozen_string_literal: true

require 'test_helper'
require 'support/check_practices_fixtures'

# `rails thecore:check_practices`' Scaffold Files and Models checks and the locale files'
# readability (GEN-056, GEN-057, GEN-060, GEN-061). See check_practices_task_test.rb for the task
# contract and support/check_practices_fixtures.rb for the shared helpers.
module Thecore
  class CheckPracticesChecksTest < ActiveSupport::TestCase
    include CheckPracticesFixtures

    test 'GEN-056 a root with an action needs after_initialize.rb and assets.rb, with their markers' do
      with_action!

      out = invoke_task('--json')
      codes = JSON.parse(out)['violations'].pluck('code')
      assert_includes codes, 'missing_after_initialize'
      assert_includes codes, 'missing_assets'

      write_fixture('config/initializers/after_initialize.rb', "# nothing useful here\n")
      write_fixture('config/initializers/assets.rb', "# Rails.application.config.assets.precompile += %w( x.js )\n")
      out = invoke_task('--json')
      violations = JSON.parse(out)['violations']
      marker = violations.find { |v| v['code'] == 'missing_after_initialize_marker' }
      assert_equal 'after_initialize.rb is missing the `Rails.application.configure do` marker', marker['message']
      assert_equal ['error', false], marker.values_at('severity', 'fixable')
      assert_not(violations.any? { |v| v['code'].start_with?('missing_assets') }, 'a commented marker counts')
    end

    test 'GEN-056 a root without actions needs no scaffold file' do
      build_atom_fixture!('sample_atom')
      write_fixture('vendor/submodules/sample_atom/app/models/plain_fixture.rb',
                    "class PlainFixture < ApplicationRecord\nend\n")

      status, out = exit_status

      assert_equal 0, status
      assert_equal "✅ No violations found.\n", out
    end

    test 'GEN-057 a model without concern includes has no model violation' do
      write_fixture('app/models/no_concern_fixture.rb', "class NoConcernFixture < ApplicationRecord\nend\n")

      assert_equal "✅ No violations found.\n", invoke_task
    end

    test 'GEN-057 an include needs its concern file, and the concern file its markers' do
      write_fixture('app/models/foo.rb', "class Foo < ApplicationRecord\n  include Api::Foo\n  include RailsAdmin::Foo\nend\n")
      write_fixture('app/models/concerns/api/foo.rb', "module Api::Foo\nend\n")
      write_fixture('app/models/foo_bar_fixture.rb', "class FooBarFixture < ApplicationRecord\n  include Api::FooBarFixtureX\nend\n")

      violations = JSON.parse(invoke_task('--json'))['violations']

      assert_equal([
        ["Foo: api concern missing 'extend ActiveSupport::Concern' marker", 'api_concern_missing_marker'],
        ["Foo: api concern missing 'cattr_accessor :json_attrs' marker", 'api_concern_missing_marker'],
        ['Foo: includes RailsAdmin::Foo but its concern file is missing', 'orphan_rails_admin_include']
      ], violations.map { |v| v.values_at('message', 'code') })
      assert(violations.none? { |v| v['fixable'] })
    end

    test 'GEN-060 a locale file with an alias or a date is one non-fixable warning, and the audit goes on' do
      with_valid_scaffold_files!
      with_action!
      write_fixture('config/locales/aliased.yml', "en:\n  a: &x 1\n  b: *x\n")
      write_fixture('config/locales/dated.yml', "en:\n  d: 2026-01-01\n")

      violations = JSON.parse(invoke_task('--json'))['violations']

      unreadable = violations.select { |v| v['code'] == 'unreadable_locale_file' }
      assert_equal([
        ["aliased.yml can't be read as plain YAML (Psych::AliasesNotEnabled): " \
         'its action locale entries are not checked',
         'warning', false],
        ["dated.yml can't be read as plain YAML (Psych::DisallowedClass): its action locale entries are not checked",
         'warning', false]
      ], unreadable.map { |v| v.values_at('message', 'severity', 'fixable') })
      assert_includes violations.pluck('code'), 'missing_action_locale_entry'
    end

    test 'GEN-061 an ATOM without actions and hand-written companions give no error' do
      # The fleet's shape: model_driven_api-like ATOM (models, no actions, no scaffold files) and a
      # host action whose companions were written by hand.
      build_atom_fixture!('model_only_atom')
      write_fixture('vendor/submodules/model_only_atom/app/models/token_fixture.rb',
                    "class TokenFixture < ApplicationRecord\nend\n")
      with_valid_scaffold_files!
      with_action!
      with_probe_action_required!
      write_fixture('app/views/rails_admin/main/probe_action.html.erb', "<%= render 'shared/probe' %>\n")
      write_fixture('app/assets/javascripts/rails_admin/actions/probe_action.js', "// hand-written\n")
      write_fixture('app/assets/stylesheets/rails_admin/actions/probe_action.scss', "// hand-written\n")

      status, out = exit_status

      assert_equal 0, status
      assert_no_match(/model_only_atom/, out)
      assert_no_match(/\[ERROR\]/, out)
    end
  end
end
