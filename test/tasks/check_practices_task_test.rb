require "test_helper"
require "support/check_practices_fixtures"

# `rails thecore:check_practices`: task contract, scope, Scaffold Files, Models and the locale
# files' readability (GEN-054..GEN-057, GEN-060, GEN-061). check_practices_actions_test.rb covers
# the Actions check and `--fix` (GEN-058, GEN-059). See support/check_practices_fixtures.rb for
# the shared fixture/invocation helpers.
class Thecore::CheckPracticesTaskTest < ActiveSupport::TestCase
  include CheckPracticesFixtures

  ACTION = <<~RUBY.freeze
    RailsAdmin::Config::Actions.add_action "probe_action", :base, :root do
        http_methods [:get]
    end
  RUBY

  def with_action!(root = "")
    base = root.empty? ? "config" : "#{root}/lib"
    register_action_fix_cleanup!
    write_fixture("#{base}/root_actions/probe_action.rb", ACTION)
  end

  def exit_status(*cli_args)
    status = 0
    out, = capture_io do
      invoke_with_argv(cli_args)
    rescue SystemExit => e
      status = e.status
    end
    [status, out]
  end

  test "GEN-054 violations are printed grouped by file, sorted, and an error exits 1" do
    with_action!
    write_fixture("config/initializers/after_initialize.rb", "# missing marker\n")
    write_fixture("config/initializers/assets.rb", "# missing marker\n")

    status, out = exit_status

    assert_equal 1, status
    after_initialize_path = File.join(DUMMY_ROOT, "config/initializers/after_initialize.rb")
    assets_path = File.join(DUMMY_ROOT, "config/initializers/assets.rb")
    assert_match(/#{Regexp.escape(after_initialize_path)}:\n  \[ERROR\] after_initialize\.rb is missing the `Rails\.application\.configure do` marker/, out)
    assert_match(/#{Regexp.escape(assets_path)}:\n  \[ERROR\] assets\.rb is missing the `Rails\.application\.config\.assets\.precompile` marker/, out)
    files = out.scan(/^(\S.*):$/).flatten
    assert_equal files.sort, files
  end

  test "GEN-054 no violations prints the all-clear and exits 0" do
    status, out = exit_status

    assert_equal 0, status
    assert_equal "✅ No violations found.\n", out
  end

  test "GEN-054 warnings alone are printed and exit 0" do
    with_valid_scaffold_files!
    with_action!
    write_fixture("config/initializers/after_initialize.rb",
      "Rails.application.configure do\n  config.after_initialize do\n    require Rails.root.join('config', 'root_actions', 'probe_action').to_s\n  end\nend\n")
    write_fixture("app/views/rails_admin/main/probe_action.html.erb", "<p>hand-written</p>\n")
    write_fixture("app/assets/javascripts/rails_admin/actions/probe_action.js", "// hand-written\n")
    write_fixture("app/assets/stylesheets/rails_admin/actions/probe_action.scss", "// hand-written\n")

    status, out = exit_status

    assert_equal 0, status
    assert_match(/\[WARNING\] probe_action: companion view missing 'stylesheet_link_tag' marker/, out)
    assert_match(/\[WARNING\] probe_action: missing locale entry in en\.yml/, out)
    refute_match(/\[ERROR\]/, out)
  end

  test "GEN-054 --json emits the structured violation schema" do
    with_action!
    write_fixture("config/initializers/after_initialize.rb", "# missing marker\n")
    write_fixture("config/initializers/assets.rb", "Rails.application.config.assets.precompile += %w( foo.js )\n")

    status, out = exit_status("--json")

    assert_equal 1, status
    data = JSON.parse(out)
    assert_equal ["violations"], data.keys
    violation = data["violations"].find { |v| v["code"] == "missing_after_initialize_marker" }
    assert_equal %w[file line message severity fixable code], violation.keys
    assert_equal [0, "error", false], violation.values_at("line", "severity", "fixable")
  end

  test "GEN-055 the host app and every ATOM under vendor/submodules/ are scanned by default" do
    build_atom_fixture!("sample_atom")
    with_action!("vendor/submodules/sample_atom")
    write_fixture("vendor/submodules/sample_atom/config/initializers/assets.rb", "Rails.application.config.assets.precompile += %w( foo.js )\n")

    out = invoke_task

    assert_match(%r{vendor/submodules/sample_atom/config/initializers/after_initialize\.rb:\n\s+\[ERROR\] Missing Scaffold File: after_initialize\.rb}, out)
  end

  test "GEN-055 --atom=NAME scans only that ATOM" do
    build_atom_fixture!("sample_atom")
    with_action!("vendor/submodules/sample_atom")
    with_action!

    out = invoke_task("--atom=sample_atom")

    assert_match(%r{vendor/submodules/sample_atom/config/initializers/after_initialize\.rb}, out)
    refute_match(/^#{Regexp.escape(DUMMY_ROOT.to_s)}\/config\//, out)
  end

  test "GEN-055 an unknown --atom aborts with the generators' message and exit 1" do
    status = nil
    out, err = capture_io do
      invoke_with_argv(["--atom=nope"])
    rescue SystemExit => e
      status = e.status
    end

    assert_equal 1, status
    assert_includes out + err, "No ATOM named 'nope' found at #{DUMMY_ROOT}/vendor/submodules/nope (expected a nope.gemspec or nope.gemspec inside it)."
  end

  test "GEN-056 a root with an action needs after_initialize.rb and assets.rb, with their markers" do
    with_action!

    out = invoke_task("--json")
    codes = JSON.parse(out)["violations"].map { |v| v["code"] }
    assert_includes codes, "missing_after_initialize"
    assert_includes codes, "missing_assets"

    write_fixture("config/initializers/after_initialize.rb", "# nothing useful here\n")
    write_fixture("config/initializers/assets.rb", "# Rails.application.config.assets.precompile += %w( x.js )\n")
    out = invoke_task("--json")
    violations = JSON.parse(out)["violations"]
    marker = violations.find { |v| v["code"] == "missing_after_initialize_marker" }
    assert_equal "after_initialize.rb is missing the `Rails.application.configure do` marker", marker["message"]
    assert_equal ["error", false], marker.values_at("severity", "fixable")
    refute(violations.any? { |v| v["code"].start_with?("missing_assets") }, "a commented marker counts")
  end

  test "GEN-056 a root without actions needs no scaffold file" do
    build_atom_fixture!("sample_atom")
    write_fixture("vendor/submodules/sample_atom/app/models/plain_fixture.rb", "class PlainFixture < ApplicationRecord\nend\n")

    status, out = exit_status

    assert_equal 0, status
    assert_equal "✅ No violations found.\n", out
  end

  test "GEN-057 a model without concern includes has no model violation" do
    write_fixture("app/models/no_concern_fixture.rb", "class NoConcernFixture < ApplicationRecord\nend\n")

    assert_equal "✅ No violations found.\n", invoke_task
  end

  test "GEN-057 an include needs its concern file, and the concern file its markers" do
    write_fixture("app/models/foo.rb", "class Foo < ApplicationRecord\n  include Api::Foo\n  include RailsAdmin::Foo\nend\n")
    write_fixture("app/models/concerns/api/foo.rb", "module Api::Foo\nend\n")
    write_fixture("app/models/foo_bar_fixture.rb", "class FooBarFixture < ApplicationRecord\n  include Api::FooBarFixtureX\nend\n")

    violations = JSON.parse(invoke_task("--json"))["violations"]

    assert_equal [
      ["Foo: api concern missing 'extend ActiveSupport::Concern' marker", "api_concern_missing_marker"],
      ["Foo: api concern missing 'cattr_accessor :json_attrs' marker", "api_concern_missing_marker"],
      ["Foo: includes RailsAdmin::Foo but its concern file is missing", "orphan_rails_admin_include"],
    ], violations.map { |v| v.values_at("message", "code") }
    assert(violations.none? { |v| v["fixable"] })
  end

  test "GEN-060 a locale file with an alias or a date is one non-fixable warning, and the audit goes on" do
    with_valid_scaffold_files!
    with_action!
    write_fixture("config/locales/aliased.yml", "en:\n  a: &x 1\n  b: *x\n")
    write_fixture("config/locales/dated.yml", "en:\n  d: 2026-01-01\n")

    violations = JSON.parse(invoke_task("--json"))["violations"]

    unreadable = violations.select { |v| v["code"] == "unreadable_locale_file" }
    assert_equal [
      ["aliased.yml can't be read as plain YAML (Psych::AliasesNotEnabled): its action locale entries are not checked", "warning", false],
      ["dated.yml can't be read as plain YAML (Psych::DisallowedClass): its action locale entries are not checked", "warning", false],
    ], unreadable.map { |v| v.values_at("message", "severity", "fixable") }
    assert_includes violations.map { |v| v["code"] }, "missing_action_locale_entry"
  end

  test "GEN-061 an ATOM without actions and hand-written companions give no error" do
    # The fleet's shape: model_driven_api-like ATOM (models, no actions, no scaffold files) and a
    # host action whose companions were written by hand.
    build_atom_fixture!("model_only_atom")
    write_fixture("vendor/submodules/model_only_atom/app/models/token_fixture.rb", "class TokenFixture < ApplicationRecord\nend\n")
    with_valid_scaffold_files!
    with_action!
    write_fixture("config/initializers/after_initialize.rb",
      "Rails.application.configure do\n  config.after_initialize do\n    require Rails.root.join('config', 'root_actions', 'probe_action').to_s\n  end\nend\n")
    write_fixture("app/views/rails_admin/main/probe_action.html.erb", "<%= render 'shared/probe' %>\n")
    write_fixture("app/assets/javascripts/rails_admin/actions/probe_action.js", "// hand-written\n")
    write_fixture("app/assets/stylesheets/rails_admin/actions/probe_action.scss", "// hand-written\n")

    status, out = exit_status

    assert_equal 0, status
    refute_match(/model_only_atom/, out)
    refute_match(/\[ERROR\]/, out)
  end
end
