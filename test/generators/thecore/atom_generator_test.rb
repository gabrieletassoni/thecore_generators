require "test_helper"
require "generators/thecore/atom/atom_generator"
require "fileutils"
require "tmpdir"
require "open3"
require "minitest/mock"

class Thecore::Generators::AtomGeneratorTest < Rails::Generators::TestCase
  tests Thecore::Generators::AtomGenerator

  GEM_ROOT = File.expand_path("../../..", __dir__)

  # Same fixture tree test/templates/app_template_test.rb already points
  # THECORE_SAMPLES_SOURCE at (thecore_generators#18/#22) - reused, not
  # duplicated, so the two test suites can never drift on what "the samples
  # fixture" contains. Anchored off GEM_ROOT (not a hand-counted "../../" from
  # this file's own nesting depth) so it stays correct if either test file ever
  # moves - app_template_test.rb's own copy of this constant predates this one
  # and still uses the hand-counted form.
  SAMPLES_FIXTURE_DIR = File.join(GEM_ROOT, "test", "fixtures", "thecore_samples")

  # Deliberately NOT under this gem's own tmp/ (unlike every other generator test in
  # this suite) - #create_rails_engine shells out to a real `bundle exec rails
  # plugin new`, and plain `rails` (railties' exe/rails, via
  # Rails::AppLoader.exec_app) walks *up* the directory tree from cwd looking for a
  # bin/rails to delegate to before ever running as the `plugin new` generator. This
  # gem lives nested under the host backend repo, which has its own bin/rails a few
  # directories up - a destination_root under this gem's own tmp/ would hit that
  # walk-up and silently delegate into the *host app's* bin/rails instead (the exact
  # trap test/templates/app_template_test.rb already documents and hit directly
  # while writing thecore_generators#17). A path under the system tmp dir means the
  # walk-up finds nothing to delegate to, so `bundle exec rails plugin new` runs
  # generically, as intended.
  destination File.join(Dir.tmpdir, "thecore_generators_atom_test")

  NON_INTERACTIVE_ARGS = [
    "--non-interactive",
    "--summary=TCP Debugger",
    "--description=Debugs TCP connections",
    "--author=Alchemic IT",
    "--email=dev@alchemic.it",
    "--url=https://github.com/example/tcp_debugger",
  ].freeze

  # point_samples_source_at_fixture! runs first, deliberately: if a later setup
  # callback raises, teardown still runs, and restore_samples_source! must have
  # something real to restore rather than wiping out a developer's own exported
  # THECORE_SAMPLES_SOURCE for the rest of the (single, shared - no parallel
  # workers in this suite) test process.
  setup :point_samples_source_at_fixture!
  setup :prepare_destination
  setup :create_vendor_submodules_dir!
  setup :create_host_gemfile!
  teardown :restore_samples_source!

  test "GEN-036 fails with a clear error when vendor/submodules doesn't exist yet" do
    FileUtils.rm_rf(File.join(destination_root, "vendor"))

    error = assert_raises(Thor::Error) { run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS, debug: true }
    assert_match(/vendor\/submodules does not exist/, error.message)
  end

  test "GEN-036 rejects a name with shell metacharacters or spaces instead of word-splitting into the shell-out" do
    error = assert_raises(Thor::Error) { run_generator ["tcp debugger"] + NON_INTERACTIVE_ARGS, debug: true }
    assert_match(/not a valid ATOM name/, error.message)
  end

  test "GEN-036 refuses to overwrite an existing vendor/submodules entry with the same name" do
    FileUtils.mkdir_p(File.join(destination_root, "vendor", "submodules", "tcp_debugger"))

    error = assert_raises(Thor::Error) { run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS, debug: true }
    assert_match(/tcp_debugger already exists/, error.message)
  end

  test "GEN-036 GEN-038 --non-interactive without the required flags aborts, listing exactly what's missing" do
    error = assert_raises(Thor::Error) do
      run_generator ["tcp_debugger", "--non-interactive", "--summary=Only this one"], debug: true
    end
    assert_match(/--description/, error.message)
    assert_match(/--author/, error.message)
    assert_match(/--email/, error.message)
    assert_match(/--url/, error.message)
    refute_match(/--summary/, error.message)
  end

  test "GEN-037 the help says NAME is underscored" do
    assert_includes Thecore::Generators::AtomGenerator.desc,
      "NAME is underscored, as Rails does: my-atom becomes vendor/submodules/my_atom and the gem my_atom."
  end

  test "GEN-038 without a TTY it is non-interactive: the five fields come only from the options" do
    error = Thecore::Generators::TtyDetection.stub(:real_tty?, false) do
      assert_raises(Thor::Error) { run_generator ["tcp_debugger", "--summary=Only this one"], debug: true }
    end

    assert_equal "Missing required flags for --non-interactive: --description, --author, --email, --url", error.message
    assert_equal [], Dir.children(File.join(destination_root, "vendor", "submodules"))
  end

  LINE = "https://raw.githubusercontent.com/gabrieletassoni/thecore/atom-ci/v3".freeze

  # ADR 0012: with no --with the ATOM depends on Rails alone, is on the ATOM CI line from its first
  # commit, and its own suite passes the way the line's test job runs it.
  test "GEN-041, GEN-042, GEN-043, GEN-044, GEN-045, GEN-046, GEN-047, GEN-049, GEN-051, GEN-052 with no --with, generates a minimal ATOM on the ATOM CI line whose suite passes" do
    output = run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS

    atom = "vendor/submodules/tcp_debugger"

    assert_ruby_file "#{atom}/tcp_debugger.gemspec" do |content|
      assert_equal ['spec.add_dependency "rails", ">= 8.1", "< 8.2"'],
        content.scan(/^\s*spec\.add(?:_runtime)?_dependency.*$/).map(&:strip),
        "expected Rails, on the line's Rails line, to be the only dependency"
      assert_match(/spec\.authors\s*=\s*\["Alchemic IT"\]/, content)
      assert_match(/spec\.email\s*=\s*\["dev@alchemic\.it"\]/, content)
      assert_match(/spec\.homepage\s*=\s*"https:\/\/github\.com\/example\/tcp_debugger"/, content)
      assert_match(/spec\.summary\s*=\s*"TCP Debugger"/, content)
      assert_match(/spec\.description\s*=\s*"Debugs TCP connections"/, content)
      assert_match(/^\s*spec\.license\s*=\s*"MIT"$/, content)
      assert_match(/spec\.metadata\["allowed_push_host"\]\s*=\s*"https:\/\/rubygems\.org"/, content)
      assert_match(/spec\.metadata\["source_code_uri"\]\s*=\s*spec\.homepage/, content)
      assert_match(/spec\.metadata\["changelog_uri"\]\s*=\s*"#\{spec\.homepage\}\/blob\/release\/3\/CHANGELOG\.md"/, content)
    end
    assert_file "#{atom}/MIT-LICENSE", /Alchemic IT/
    assert_ruby_file "#{atom}/lib/tcp_debugger.rb" do |content|
      assert_equal ['require "tcp_debugger/version"', 'require "tcp_debugger/engine"'],
        content.scan(/^require .*$/), "expected no Thecore dependency to be required"
    end

    # The Gemfile: gemspec plus the Dummy app's dev/test gems, nothing else.
    assert_file "#{atom}/Gemfile" do |content|
      assert_equal [%(gem "pg"), %(gem "minitest", "~> 5.25"), %(gem "minitest-reporters", "~> 1.8")],
        content.scan(/^\s*gem .*$/).map(&:strip)
      assert_match(/^gemspec$/, content)
      assert_match(%r{^source "https://rubygems\.org"$}, content)
      refute_match(/^\s*source .* do$/, content)
    end

    # No Devise or CanCanCan in the bundle: no host pieces in the Dummy app, no abilities.
    assert_no_file "#{atom}/test/dummy/app/models/ability.rb"
    assert_no_file "#{atom}/test/dummy/config/initializers/devise.rb"
    assert_no_file "#{atom}/test/dummy/app/channels/application_cable/connection.rb"
    assert_no_file "#{atom}/config/initializers/abilities.rb"
    assert_ruby_file "#{atom}/test/dummy/config/application.rb" do |content|
      refute_match(/config\.assets/, content)
    end

    # The dummy app runs on PostgreSQL, the only database Thecore targets (never SQLite).
    assert_file "#{atom}/test/dummy/config/database.yml" do |content|
      config = YAML.safe_load(content, aliases: true)
      %w[development test production].each do |env|
        assert_equal "postgresql", config[env]["adapter"], "#{env} should use PostgreSQL"
        assert_equal "tcp_debugger_#{env}", config[env]["database"]
      end
    end
    # The test-database rule: under the devcontainer's global DATABASE_URL (pointing at the
    # host app's development database), a test run keeps the server/credentials but always
    # uses the ATOM's own test database, so running the tests never touches development data.
    assert_equal "postgres://postgres:postgres@db:5432/tcp_debugger_test?sslmode=disable",
      database_url_seen_by_dummy_boot(atom, "postgres://postgres:postgres@db:5432/myapp_development?sslmode=disable")
    # A URL naming only the server (the CI samples' form) keeps its host and gains the database.
    assert_equal "postgres://postgres:postgres@db:5432/tcp_debugger_test",
      database_url_seen_by_dummy_boot(atom, "postgres://postgres:postgres@db:5432")

    # Only the thin callers of the ATOM CI line: push/PR, release and nightly, publish target only.
    workflows = Dir.children(File.join(destination_root, atom, ".github/workflows")) - [".keep"]
    assert_equal ["gempush.yml"], workflows
    assert_no_file "#{atom}/.github/dependabot.yml"
    gempush = YAML.safe_load(File.read(File.join(destination_root, atom, ".github/workflows/gempush.yml")))
    triggers = gempush.fetch(true, gempush["on"])
    assert_equal({ "branches" => ["release/3"] }, triggers["pull_request"])
    assert triggers.key?("push") && triggers["push"].nil?, "expected every push to run the line"
    assert_equal [{ "cron" => "0 4 * * *" }], triggers["schedule"], "expected the nightly"
    assert_equal({ "atom-ci" => {
      "uses" => "gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3",
      "with" => { "publish-target" => "rubygems" },
      "secrets" => { "RUBYGEMS_AUTH_TOKEN" => "${{ secrets.RUBYGEMS_AUTH_TOKEN }}" },
    } }, gempush["jobs"])
    assert_equal({ "contents" => "write" }, gempush["permissions"])
    assert_file "#{atom}/.gitlab-ci.yml" do |content|
      assert_equal({
        "include" => [{ "remote" => "#{LINE}/ci/versions.yml" }, { "remote" => "#{LINE}/ci/gitlab/atom-ci.yml" }],
        "variables" => { "ATOM_CI_PUBLISH_TARGET" => "rubygems" },
      }, YAML.safe_load(content))
    end
    # What the line provides is not copied into the ATOM.
    assert_no_file "#{atom}/script/security_summary.rb"
    assert_no_file "#{atom}/test/script/security_summary_test.rb"
    # Ignore files only when a finding needs one.
    assert_no_file "#{atom}/config/brakeman.ignore"
    assert_no_file "#{atom}/.bundler-audit.yml"

    # Lint files: the line's rubocop base, and nothing from Rails' omakase setup.
    assert_file "#{atom}/.rubocop.yml" do |content|
      config = YAML.safe_load(content)
      assert_equal ["#{LINE}/ci/rubocop.yml"], config["inherit_from"]
      # The line publishes with an API key, which an MFA-required gem refuses.
      assert_equal({ "inherit_from" => ["#{LINE}/ci/rubocop.yml"], "Gemspec/RequireMFA" => { "Enabled" => false } }, config)
    end
    assert_file "#{atom}/.rubocop", "--ignore-parent-exclusion\n"
    assert_no_file "#{atom}/bin/rubocop"
    assert_file "#{atom}/.gitignore" do |content|
      entries = content.lines.map(&:strip)
      ["Gemfile.lock", ".rubocop-https*", "/.atom-ci/", "Gemfile.atom-ci*", "/coverage/", "/.env*",
       "/test/dummy/config/*.key"].each do |entry|
        assert_includes entries, entry
      end
    end

    # The empty Behaviour inventory, with the header the behaviour-inventory skill keeps.
    assert_file "#{atom}/docs/BEHAVIOUR_INVENTORY.md" do |content|
      assert content.start_with?(<<~MARKDOWN), "unexpected inventory header:\n#{content}"
        # Behaviour inventory: tcp_debugger

        - **ATOM**: tcp_debugger, release line 3 (0.1.0)
        - **Last full audit**: none
        - **Seams**: none yet
      MARKDOWN
      refute_match(/^\| [A-Z]{3}-\d{3} /, content, "expected no entries yet")
    end

    %w[
      db/migrate app/models/concerns/api app/models/concerns/rails_admin
      config/initializers config/locales lib/root_actions lib/member_actions
      lib/collection_actions app/assets/javascripts app/assets/stylesheets
      app/views/rails_admin/main
    ].each { |dir| assert_file "#{atom}/#{dir}/.keep" }
    assert_ruby_file "#{atom}/config/initializers/after_initialize.rb", /config\.after_initialize do/
    assert_ruby_file "#{atom}/config/initializers/add_to_db_migration.rb", /paths\["db\/migrate"\]/
    assert_ruby_file "#{atom}/db/seeds.rb", /Seeding Data into DB from tcp_debugger/
    assert_file "#{atom}/config/locales/en.yml" do |content|
      assert_nil YAML.safe_load(content)["en"]
    end
    assert_file "#{atom}/config/locales/it.yml"

    # The JUnit report the line keeps: minitest-reporters, active only when JUNIT_REPORT_DIR is set.
    assert_ruby_file "#{atom}/test/support/junit_report.rb", /if ENV\["JUNIT_REPORT_DIR"\]/
    assert_ruby_file "#{atom}/test/test_helper.rb", %r{require_relative "support/junit_report"}
    assert_file "#{atom}/CLAUDE.md" do |content|
      assert_equal File.read(File.join(SAMPLES_FIXTURE_DIR, "ATOM_CLAUDE.md")), content
    end

    # A local repository on release/3, the only branch that publishes, with one commit.
    log = Dir.chdir(File.join(destination_root, atom)) { `git log --oneline` }
    assert_equal 1, log.lines.size, "expected exactly one initial commit, got:\n#{log}"
    branch = Dir.chdir(File.join(destination_root, atom)) { `git branch --show-current`.strip }
    assert_equal "release/3", branch
    tracked = Dir.chdir(File.join(destination_root, atom)) { `git ls-files`.lines(chomp: true) }
    refute_includes tracked, "Gemfile.lock"
    assert_includes output, "git push -u origin release/3"
    assert_includes output, "git submodule add -b release/3 <remote-url> vendor/submodules/tcp_debugger"
    assert_includes output, 'gem "tcp_debugger", path: "vendor/submodules/tcp_debugger"'
    assert_includes output, "bundle update tcp_debugger --conservative"
    # The ATOM's own tests, the way the line runs them; RAILS_ENV=test creates the test database also
    # under the devcontainer's DATABASE_URL, where a plain db:create makes only the development one (#55).
    assert_includes output, "bundle install && (cd test/dummy && RAILS_ENV=test bin/rails db:create) && bundle exec rake test"
    assert_file "Gemfile", /gem "tcp_debugger", path: "vendor\/submodules\/tcp_debugger"/

    assert_generated_atom_passes_line_test(atom)
    # Without a lockfile the ATOM resolves the newest Rails its gemspec allows: 8.1, never 8.2.
    assert_match(/^    rails \(8\.1\.\d/, File.read(File.join(destination_root, atom, "Gemfile.lock")))
  end

  # ADR 0012: a --with dependency is declared at `~> X.Y` of the version the host resolves, and the
  # Dummy app gets the host pieces Devise and CanCanCan expect. A private --gem-host publishes there.
  test "GEN-039, GEN-041, GEN-045, GEN-046 --with=thecore_backend_commons depends on the host's resolved version and its suite passes" do
    # The fixture host lockfile, not this suite's own: the Dummy app declares only this gem, so its
    # bundle resolves no Thecore ATOM (thecore ADR 0012/0014). 3.16.0 is published on RubyGems, so
    # the generated ATOM's own `bundle install` resolves it for real.
    write_host_lockfile!
    requirement = "~> 3.16"

    output = run_generator ["tcp_debugger", "--with=thecore_backend_commons",
      "--gem-host=https://gems.example.com/"] + NON_INTERACTIVE_ARGS

    atom = "vendor/submodules/tcp_debugger"

    assert_ruby_file "#{atom}/tcp_debugger.gemspec" do |content|
      assert_equal ['spec.add_dependency "rails", ">= 8.1", "< 8.2"',
                    %(spec.add_dependency "thecore_backend_commons", "#{requirement}")],
        content.scan(/^\s*spec\.add(?:_runtime)?_dependency.*$/).map(&:strip)
      # --gem-host: the gem is pushed to the private server, and only there.
      assert_match(/spec\.metadata\["allowed_push_host"\]\s*=\s*"https:\/\/gems\.example\.com"$/, content)
      # A gem on a private server is a first-party, proprietary package (thecore ADR 0015).
      assert_match(/^\s*spec\.license\s*=\s*"LicenseRef-Bancolini-Proprietary"$/, content)
      refute_match(/MIT-LICENSE/, content)
    end
    assert_no_file "#{atom}/MIT-LICENSE"
    assert_ruby_file "#{atom}/lib/tcp_debugger.rb", /^require "thecore_backend_commons"$/
    # Still only gemspec plus the dev/test gems: the dependency lives in the gemspec.
    assert_file "#{atom}/Gemfile" do |content|
      assert_equal [%(gem "pg"), %(gem "minitest", "~> 5.25"), %(gem "minitest-reporters", "~> 1.8")],
        content.scan(/^\s*gem .*$/).map(&:strip)
    end

    # thecore_backend_commons brings Devise and CanCanCan: the host pieces the Thecore engines need.
    assert_ruby_file "#{atom}/test/dummy/app/models/ability.rb", /class Ability\n  include CanCan::Ability/
    assert_ruby_file "#{atom}/test/dummy/config/initializers/devise.rb", %r{require "devise/orm/active_record"}
    # Rails 8 no longer generates app/channels/application_cable, which thecore_backend_commons
    # extends at boot (its channels subclass ApplicationCable::Channel).
    assert_ruby_file "#{atom}/test/dummy/app/channels/application_cable/connection.rb",
      /module ApplicationCable\n  class Connection < ActionCable::Connection::Base/
    assert_ruby_file "#{atom}/test/dummy/app/channels/application_cable/channel.rb",
      /module ApplicationCable\n  class Channel < ActionCable::Channel::Base/
    # The host's asset pipeline, which those engines configure at boot (ADR 0014 kind C).
    assert_ruby_file "#{atom}/test/dummy/config/application.rb", /^    config\.assets = ActiveSupport::OrderedOptions\.new/
    assert_ruby_file "#{atom}/config/initializers/abilities.rb" do |content|
      assert_match(/module Abilities/, content)
      assert_match(/class TcpDebugger/, content)
    end

    # The callers publish to the private server, the GitHub one with that server's key.
    gempush = YAML.safe_load(File.read(File.join(destination_root, atom, ".github/workflows/gempush.yml")))
    assert_equal({ "publish-target" => "https://gems.example.com/" }, gempush.dig("jobs", "atom-ci", "with"))
    assert_equal({ "RUBYGEMS_AUTH_TOKEN" => "${{ secrets.GEMS_REPO_CREDENTIALS }}" },
      gempush.dig("jobs", "atom-ci", "secrets"))
    assert_equal "https://gems.example.com/",
      YAML.safe_load(File.read(File.join(destination_root, atom, ".gitlab-ci.yml"))).dig("variables", "ATOM_CI_PUBLISH_TARGET")
    assert_includes output, 'source "https://gems.example.com/" do'

    assert_generated_atom_passes_line_test(atom)
  end

  test "GEN-039 --with rejects a name the host's bundle doesn't resolve, before creating anything" do
    write_host_lockfile!

    error = assert_raises(Thor::Error) do
      run_generator ["tcp_debugger", "--with=thecore_backend_commons,thecore_nope"] + NON_INTERACTIVE_ARGS, debug: true
    end
    assert_match(/thecore_nope/, error.message)
    refute_match(/thecore_backend_commons/, error.message)
    assert_no_directory "vendor/submodules/tcp_debugger"
  end

  test "GEN-039 --with needs the host's Gemfile.lock to know the resolved versions" do
    error = assert_raises(Thor::Error) do
      run_generator ["tcp_debugger", "--with=thecore_backend_commons"] + NON_INTERACTIVE_ARGS, debug: true
    end
    assert_match(/Gemfile\.lock/, error.message)
    assert_no_directory "vendor/submodules/tcp_debugger"
  end

  # ADR 0012: the API/Admin opt-out and its hard-coded versions gave way to --with.
  test "GEN-039 --skip-api-admin-deps is gone" do
    refute_includes Thecore::Generators::AtomGenerator.class_options.keys, :skip_api_admin_deps
  end

  test "GEN-038 interactively asks which Thecore ATOMs it depends on, until the host resolves every name" do
    write_host_lockfile!
    generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], {}, destination_root: destination_root)
    questions = []
    answers = ["thecore_nope", " thecore_backend_commons , "]

    chosen = nil
    out = capture(:stdout) do
      Thecore::Generators::TtyDetection.stub(:real_tty?, true) do
        generator.stub(:ask, ->(question, *) { questions << question; answers.shift }) do
          chosen = generator.collect_dependencies
        end
      end
    end

    assert_equal ["Thecore ATOMs this ATOM depends on (comma separated, empty for none):"] * 2, questions
    assert_match(/thecore_nope/, out)
    assert_equal({ "thecore_backend_commons" => "~> 3.16" }, chosen)
  end

  test "GEN-038 interactively, --with answers the question without a prompt" do
    write_host_lockfile!
    generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], { with: "thecore_backend_commons" },
      destination_root: destination_root)

    chosen = Thecore::Generators::TtyDetection.stub(:real_tty?, true) do
      generator.stub(:ask, ->(*) { flunk "expected no prompt with --with" }) { generator.collect_dependencies }
    end

    assert_equal({ "thecore_backend_commons" => "~> 3.16" }, chosen)
  end

  test "GEN-038 interactively, an empty answer means no Thecore dependency" do
    generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], {}, destination_root: destination_root)

    chosen = Thecore::Generators::TtyDetection.stub(:real_tty?, true) do
      generator.stub(:ask, "") { generator.collect_dependencies }
    end

    assert_equal({}, chosen)
  end

  test "GEN-049 without rubocop in the host's bundle, says to autocorrect the ATOM before the first push" do
    generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], {}, destination_root: destination_root)

    out = capture(:stdout) { Gem.stub(:loaded_specs, {}) { generator.autocorrect_lint } }

    assert_match(%r{run `rubocop -A` in vendor/submodules/tcp_debugger before the first push}, out)
  end

  test "GEN-036 --gem-host accepts only a host name, not a path" do
    error = assert_raises(Thor::Error) do
      run_generator ["tcp_debugger", "--gem-host=gems.example.com/private"] + NON_INTERACTIVE_ARGS, debug: true
    end
    assert_match(/--gem-host/, error.message)
    assert_no_directory "vendor/submodules/tcp_debugger"
  end

  test "GEN-052 does not duplicate an existing host Gemfile entry for the same gem name" do
    File.write(File.join(destination_root, "Gemfile"),
      "source \"https://rubygems.org\"\n\ngem 'tcp_debugger', '~> 1.0'\n")

    run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS

    assert_file "Gemfile" do |content|
      assert_equal 1, content.scan(/gem\s+["']tcp_debugger["']/).size
      assert_match(/gem 'tcp_debugger', '~> 1\.0'/, content)
      refute_match(/path: "vendor\/submodules\/tcp_debugger"/, content)
    end
  end

  # S2 on thecore's REAL samples (THECORE_REAL_SAMPLES_DIR, as in the App template's S1 test;
  # defined only when it is set, so the default suite has no skips): the ATOM's CLAUDE.md
  # describes the ATOM test standard the generated files follow.
  if ENV["THECORE_REAL_SAMPLES_DIR"].to_s.strip != ""
    test "GEN-050 an ATOM generated from the real thecore samples documents the ATOM test standard it follows" do
      samples_dir = ENV["THECORE_REAL_SAMPLES_DIR"].to_s.strip
      ENV["THECORE_SAMPLES_SOURCE"] = samples_dir

      run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS
      atom = "vendor/submodules/tcp_debugger"

      claude_md = File.read(File.join(destination_root, atom, "CLAUDE.md"))
      assert_equal File.read(File.join(samples_dir, "ATOM_CLAUDE.md")), claude_md
      standard = markdown_section(claude_md, "## ATOM test standard")
      ["atom-ci/v3", "gempush.yml", ".gitlab-ci.yml", "Dummy app", "`gemspec`", ".coverage-floor.yml",
       "config/brakeman.ignore", ".bundler-audit.yml"].each do |term|
        assert_includes standard, term, "expected \"ATOM test standard\" in the ATOM's CLAUDE.md to cover #{term}"
      end
      assert_includes markdown_section(claude_md, "## Behaviour inventory"), "docs/BEHAVIOUR_INVENTORY.md"
      assert_includes markdown_section(claude_md, "## Code conventions"), "#{LINE}/ci/rubocop.yml"
      publishing = markdown_section(claude_md, "## Publishing")
      ["release/3", "allowed_push_host", "publish-target: rubygems", "ATOM_CI_PUBLISH_TARGET"].each do |term|
        assert_includes publishing, term, "expected \"Publishing\" in the ATOM's CLAUDE.md to cover #{term}"
      end
      assert_generated_atom_passes_line_test(atom)
    end
  end

  # GEN-050/GEN-053: CLAUDE.md is fetched before `rails plugin new`, so a failure creates nothing.
  test "GEN-050, GEN-053 a CLAUDE.md fetch failure aborts before anything is written" do
    ENV["THECORE_SAMPLES_SOURCE"] = File.join(Dir.tmpdir, "thecore_generators_atom_test_missing_samples")
    before = File.read(File.join(destination_root, "Gemfile"))

    error = assert_raises(SystemExit) { capture(:stderr) { run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS } }

    assert_equal 1, error.status
    assert_match(/\AFailed to fetch ATOM_CLAUDE\.md from #{Regexp.escape(ENV['THECORE_SAMPLES_SOURCE'])} \(Errno::ENOENT: .*\) -- aborting the thecore:atom generator before it wrote anything\. Set THECORE_SAMPLES_SOURCE to override the source\.\z/,
      error.message)
    assert_equal [], Dir.children(File.join(destination_root, "vendor", "submodules"))
    assert_equal before, File.read(File.join(destination_root, "Gemfile"))
  end

  # GEN-040: from a host app with a standard bin/rails (as the VS Code extension's Create ATOM runs
  # it), `rails plugin new` is delegated to the host's bin/rails from the host root; the absolute
  # path still puts the engine under vendor/submodules. Also the underscored name (GEN-037), free
  # text written as given (GEN-048, GEN-051) and the ignore list (GEN-047), without the line's suite.
  test "GEN-040, GEN-037, GEN-045, GEN-047, GEN-048, GEN-051 from a host with bin/rails the ATOM lands in vendor/submodules" do
    host = File.join(Dir.tmpdir, "thecore_generators_atom_host")
    FileUtils.rm_rf(host)
    FileUtils.mkdir_p(File.join(host, "vendor", "submodules"))
    FileUtils.mkdir_p(File.join(host, "bin"))
    FileUtils.mkdir_p(File.join(host, "config"))
    File.write(File.join(host, "bin", "rails"), <<~RUBY)
      #!/usr/bin/env ruby
      APP_PATH = File.expand_path("../config/application", __dir__)
      require_relative "../config/boot"
      require "rails/commands"
    RUBY
    FileUtils.chmod(0o755, File.join(host, "bin", "rails"))
    File.write(File.join(host, "config", "boot.rb"), %(require "bundler/setup"\n))
    File.write(File.join(host, "Gemfile"), %(source "https://rubygems.org"\n))

    output = Dir.chdir(host) do
      capture(:stdout) do
        Thecore::Generators::AtomGenerator.start(["my-atom", "--non-interactive", %(--summary=Sum \\0 with "q" \#{x}),
          "--description=Probe", %(--author=A \\1 "B"), "--email=a@b", "--url=https://example.com/my_atom"],
          destination_root: host)
      end
    end

    atom = File.join(host, "vendor", "submodules", "my_atom")
    refute File.exist?(File.join(host, "my_atom")), "the engine landed in the host root:\n#{output}"
    refute File.exist?(File.join(host, "vendor", "submodules", "my-atom"))
    assert File.exist?(File.join(atom, "my_atom.gemspec")), output
    assert File.exist?(File.join(atom, "test", "dummy", "config", "boot.rb"))
    assert_includes File.read(File.join(atom, "lib", "my_atom.rb")), %(# Sum \\0 with "q" \#{x}\nmodule MyAtom)
    assert_match(/^Copyright \d{4} A \\1 "B"$/, File.read(File.join(atom, "MIT-LICENSE")))
    spec = Gem::Specification.load(File.join(atom, "my_atom.gemspec"))
    assert_equal [%(A \\1 "B")], spec.authors
    assert_equal %(Sum \\0 with "q" \#{x}), spec.summary
    assert_equal ["MIT"], spec.licenses
    assert_equal Gem::Requirement.new(">= 3.3"), spec.required_ruby_version
    assert_equal %(A \\1 "B <a@b>), Dir.chdir(atom) { `git log -1 --format='%an <%ae>'`.strip }
    entries = File.read(File.join(atom, ".gitignore")).lines.map(&:strip)
    assert_includes entries, "/.env*"
    assert_includes entries, "/test/dummy/config/*.key"
    assert_includes File.read(File.join(host, "Gemfile")), %(gem "my_atom", path: "vendor/submodules/my_atom")
  ensure
    FileUtils.rm_rf(host) if host
  end

  private

  def create_vendor_submodules_dir!
    FileUtils.mkdir_p(File.join(destination_root, "vendor", "submodules"))
  end

  def point_samples_source_at_fixture!
    @original_samples_source = ENV["THECORE_SAMPLES_SOURCE"]
    ENV["THECORE_SAMPLES_SOURCE"] = SAMPLES_FIXTURE_DIR
  end

  def restore_samples_source!
    ENV["THECORE_SAMPLES_SOURCE"] = @original_samples_source
  end

  # A Ruby file of the generated ATOM, read with single quotes turned into double ones: rubocop's
  # autocorrect (the line's base prefers single quotes) decides the quoting, not the generator.
  def assert_ruby_file(relative, expected = nil)
    assert_file(relative) do |content|
      normalized = content.tr("'", '"')
      assert_match(expected, normalized) if expected
      yield normalized if block_given?
    end
  end

  # A host app's Gemfile.lock resolving thecore_backend_commons 3.16.0, which brings Devise and
  # CanCanCan through thecore_auth_commons.
  def write_host_lockfile!
    File.write(File.join(destination_root, "Gemfile.lock"), <<~LOCK)
      GEM
        remote: https://rubygems.org/
        specs:
          cancancan (3.7.1)
          devise (5.0.4)
          thecore_auth_commons (3.10.0)
            cancancan (~> 3.5)
            devise (~> 5.0)
          thecore_backend_commons (3.16.0)
            thecore_auth_commons (~> 3.7)

      PLATFORMS
        ruby

      DEPENDENCIES
        thecore_backend_commons

      BUNDLED WITH
         2.5.22
    LOCK
  end

  # Runs the generated dummy app's config/boot.rb in a clean Ruby process, as the test
  # helper does (RAILS_ENV=test), and returns the DATABASE_URL it ends up with. Bundler is
  # kept out of it (no outer bundle, a missing BUNDLE_GEMFILE) since the ATOM's own gems
  # aren't installed here; boot.rb skips `bundler/setup` when its Gemfile is absent.
  def database_url_seen_by_dummy_boot(atom, database_url)
    boot = File.join(destination_root, atom, "test/dummy/config/boot.rb")
    env = {
      "RAILS_ENV" => "test",
      "DATABASE_URL" => database_url,
      "BUNDLE_GEMFILE" => File.join(Dir.tmpdir, "thecore_generators_no_such_gemfile"),
    }
    stdout, stderr, status = Bundler.with_unbundled_env do
      Open3.capture3(env, "ruby", "-e", "load #{boot.dump}; print ENV['DATABASE_URL']")
    end
    assert status.success?, "loading #{boot} failed:\n#{stderr}"
    stdout
  end

  # The freshly generated ATOM passes its own suite, untouched, on PostgreSQL, run the way the
  # ATOM CI line's test job (ci/bin/test on atom-ci/v3) runs it: `bundle install` in the ATOM's
  # own bundle (outside this gem's), `RAILS_ENV=test bin/rails db:create` in test/dummy (what the
  # next steps print, #55), `rake test` from the
  # ATOM's root. The database server is whatever the dummy's database.yml/DATABASE_URL resolve to
  # (`db` in the devcontainer, the PG* service in CI); the test-database rule keeps it on
  # tcp_debugger_test either way.
  def assert_generated_atom_passes_line_test(atom)
    atom_path = File.join(destination_root, atom)
    # The line's lint job: its rubocop base at the pinned versions (this suite's own bundle), no
    # offence in the generated code.
    output, status = Bundler.with_unbundled_env do
      Open3.capture2e({ "BUNDLE_GEMFILE" => Bundler.default_gemfile.to_s }, "bundle exec rubocop --format offenses",
        chdir: atom_path)
    end
    assert status.success?, "the generated ATOM isn't lint-clean on the line's rubocop base:\n#{output}"

    # JUNIT_REPORT_DIR removed: this suite's own CI sets it, and inherited by the ATOM it would
    # switch the ATOM's output to the JUnit reporter and empty this gem's own report directory.
    env = { "BUNDLE_GEMFILE" => File.join(atom_path, "Gemfile"), "JUNIT_REPORT_DIR" => nil }
    steps = [["bundle install --quiet", atom_path], ["RAILS_ENV=test bundle exec bin/rails db:create", File.join(atom_path, "test/dummy")],
             ["bundle exec rake test", atom_path]]
    output = steps.map do |command, dir|
      output, status = Bundler.with_unbundled_env { Open3.capture2e(env, command, chdir: dir) }
      assert status.success?, "`#{command}` failed in the generated ATOM:\n#{output}"
      output
    end.last
    assert_match(/[1-9]\d* runs, \d+ assertions, 0 failures, 0 errors, 0 skips/, output, "the ATOM's own tests didn't run")

    # As the line runs it: the same suite writes the JUnit report the release keeps.
    junit_dir = File.join(atom_path, "tmp", "junit")
    output, status = Bundler.with_unbundled_env do
      Open3.capture2e(env.merge("JUNIT_REPORT_DIR" => junit_dir), "bundle exec rake test", chdir: atom_path)
    end
    assert status.success?, "`rake test` with JUNIT_REPORT_DIR failed in the generated ATOM:\n#{output}"
    reports = Dir[File.join(junit_dir, "*.xml")]
    assert_equal 1, reports.size, "expected one JUnit report in #{junit_dir}"
    assert_match(/<testsuite /, File.read(reports.first))
  end

  # The body of a "## " section, up to the next "## " heading.
  def markdown_section(markdown, heading)
    start = markdown.index(/^#{Regexp.escape(heading)}$/)
    flunk "expected a \"#{heading}\" section" unless start
    rest = markdown[(start + heading.size)..]
    rest[0, rest.index(/^## /) || rest.size]
  end

  def create_host_gemfile!
    File.write(File.join(destination_root, "Gemfile"), "source \"https://rubygems.org\"\n")
  end
end
