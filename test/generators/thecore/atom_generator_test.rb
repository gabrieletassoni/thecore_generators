require "test_helper"
require "generators/thecore/atom/atom_generator"
require "fileutils"
require "tmpdir"
require "open3"
require "shellwords"
require "minitest/mock"

class Thecore::Generators::AtomGeneratorTest < Rails::Generators::TestCase
  tests Thecore::Generators::AtomGenerator

  GEM_ROOT = File.expand_path("../../..", __dir__)
  RepoFiles = Thecore::Generators::RepoFiles

  # The Workspace's atoms/ folder, where `thecore-workspace add-atom --new` runs the generator, so the
  # generated Dummy app's standard database.yml names its databases after the ATOM (tcp_debugger_test).
  # Deliberately NOT under this gem's own tmp/ (unlike every other generator test in this suite):
  # #create_rails_engine shells out to a real `rails plugin new`, and railties' exe/rails walks *up*
  # the directory tree from cwd looking for a bin/rails to delegate to. This gem may be checked out
  # inside a host app's tree, whose bin/rails would take over; under the system tmp dir the walk-up
  # finds nothing, so `rails plugin new` runs generically, as intended.
  WORKSPACE = File.join(Dir.tmpdir, "thecore_generators_atom_test")
  destination File.join(WORKSPACE, "atoms")

  # What the next steps and the ATOM's CLAUDE.md print, and what the end-to-end tests run.
  TEST_COMMANDS = ["bundle install", RepoFiles::ATOM_CREATE_TEST_DATABASE, RepoFiles::ATOM_RUN_TESTS].freeze

  NON_INTERACTIVE_ARGS = [
    "--non-interactive",
    "--summary=TCP Debugger",
    "--description=Debugs TCP connections",
    "--author=Alchemic IT",
    "--email=dev@alchemic.it",
    "--url=https://github.com/example/tcp_debugger",
    "--forge=github",
  ].freeze

  # A host app of the same Workspace, whose Gemfile.lock --with reads (--lockfile).
  HOST_LOCKFILE = File.join(WORKSPACE, "apps", "host", "Gemfile.lock")

  setup :prepare_destination
  setup { FileUtils.rm_rf(File.join(WORKSPACE, "apps")) }

  test "GEN-036 rejects a name with shell metacharacters or spaces instead of word-splitting into the shell-out" do
    error = assert_raises(Thor::Error) { run_generator ["tcp debugger"] + NON_INTERACTIVE_ARGS, debug: true }
    assert_match(/not a valid ATOM name/, error.message)
  end

  test "GEN-036 refuses to overwrite an existing folder with the same name" do
    FileUtils.mkdir_p(File.join(destination_root, "tcp_debugger"))

    error = assert_raises(Thor::Error) { run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS, debug: true }
    assert_match(/tcp_debugger already exists/, error.message)
  end

  test "GEN-036 GEN-038 --non-interactive without the required flags aborts, listing exactly what's missing" do
    error = assert_raises(Thor::Error) do
      run_generator ["tcp_debugger", "--non-interactive", "--summary=Only this one"], debug: true
    end
    assert_equal "Missing required flags for --non-interactive: --description, --author, --email, --url, --forge",
      error.message
  end

  test "GEN-036 --forge accepts only github or gitlab" do
    error = assert_raises(Thor::Error) do
      run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS + ["--forge=bitbucket"], debug: true
    end
    assert_equal "--forge=bitbucket is not a forge - pass github or gitlab.", error.message
    assert_equal [], Dir.children(destination_root)
  end

  test "GEN-075 refuses to run inside a Rails app, naming the executable and the Workspace command" do
    FileUtils.mkdir_p(File.join(destination_root, "config"))
    FileUtils.touch(File.join(destination_root, "config", "application.rb"))

    error = assert_raises(Thor::Error) { run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS, debug: true }
    assert_equal "#{destination_root} is a Rails app: an ATOM is created outside any app, in the folder that will " \
                 "hold it (the Workspace's atoms/). Run `thecore-atom tcp_debugger ...` there, or " \
                 "`thecore-workspace add-atom --new tcp_debugger`.", error.message
    assert_equal ["config"], Dir.children(destination_root)
  end

  test "GEN-037 the help says NAME is underscored" do
    assert_includes Thecore::Generators::AtomGenerator.desc,
      "NAME is underscored, as Rails does: my-atom becomes ./my_atom and the gem my_atom."
  end

  test "GEN-038 without a TTY it is non-interactive: the fields come only from the options" do
    error = Thecore::Generators::TtyDetection.stub(:real_tty?, false) do
      assert_raises(Thor::Error) { run_generator ["tcp_debugger", "--summary=Only this one"], debug: true }
    end

    assert_equal "Missing required flags for --non-interactive: --description, --author, --email, --url, --forge",
      error.message
    assert_equal [], Dir.children(destination_root)
  end

  LINE = "https://raw.githubusercontent.com/gabrieletassoni/thecore/atom-ci/v3".freeze

  # ADR 0012: with no --with the ATOM depends on Rails alone, is on the ATOM CI line from its first
  # commit, and its own suite passes the way the line's test job runs it.
  test "GEN-041, GEN-042, GEN-043, GEN-044, GEN-045, GEN-046, GEN-047, GEN-049, GEN-050, GEN-051, GEN-052, GEN-080, GEN-086 with no --with, generates a minimal ATOM on the ATOM CI line whose suite passes" do
    output = run_generator ["tcp_debugger"] + NON_INTERACTIVE_ARGS

    atom = "tcp_debugger"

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

    # The Dummy app runs on PostgreSQL, the only database Thecore targets (never SQLite), with the
    # Workspace's standard database.yml: tcp_debugger_dev/_test after the ATOM's folder under atoms/.
    assert_file "#{atom}/test/dummy/config/database.yml", RepoFiles.database_yml
    config = rendered_database_yml(File.join(destination_root, atom, "test/dummy"))
    assert_equal %w[postgresql postgresql postgresql], config.values_at(*%w[development test production]).pluck("adapter")
    assert_equal %w[tcp_debugger_dev tcp_debugger_test], [config["development"]["database"], config["test"]["database"]]

    # Only the thin caller of the ATOM CI line for the chosen forge: push/PR, release and nightly,
    # publish target and the blocking licence gate.
    workflows = Dir.children(File.join(destination_root, atom, ".github/workflows")) - [".keep"]
    assert_equal ["gempush.yml"], workflows
    assert_no_file "#{atom}/.gitlab-ci.yml"
    assert_no_file "#{atom}/.github/dependabot.yml"
    gempush = YAML.safe_load(File.read(File.join(destination_root, atom, ".github/workflows/gempush.yml")))
    triggers = gempush.fetch(true, gempush["on"])
    assert_equal({ "branches" => ["release/3"] }, triggers["pull_request"])
    assert triggers.key?("push") && triggers["push"].nil?, "expected every push to run the line"
    assert_equal [{ "cron" => "0 4 * * *" }], triggers["schedule"], "expected the nightly"
    assert_equal({ "atom-ci" => {
      "uses" => "gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3",
      "with" => { "publish-target" => "rubygems", "licence-gate" => "blocking" },
    } }, gempush["jobs"], "expected no secret: RubyGems trusted publishing")
    assert_equal({ "contents" => "write", "id-token" => "write" }, gempush["permissions"])
    # The coverage floor the line's test job enforces (thecore#55): what the ATOM measures, rounded down.
    assert_file "#{atom}/.coverage-floor.yml" do |content|
      assert_equal({ "line" => 71, "branch" => 100 }, YAML.safe_load(content))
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
      # A private gem server is pushed with its API key, which an MFA-required gem refuses.
      assert_equal({ "inherit_from" => ["#{LINE}/ci/rubocop.yml"], "Gemspec/RequireMFA" => { "Enabled" => false } }, config)
    end
    assert_file "#{atom}/.rubocop", "--ignore-parent-exclusion\n"
    assert_no_file "#{atom}/bin/rubocop"
    assert_file "#{atom}/.gitignore" do |content|
      entries = content.lines.map(&:strip)
      ["Gemfile.lock", ".rubocop-https*", "/.atom-ci/", "Gemfile.atom-ci*", "/coverage/", "/.env*",
       "/test/dummy/config/*.key", "/Gemfile.workspace", "/Gemfile.workspace.lock"].each do |entry|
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
    # The slim CLAUDE.md from this gem: what the ATOM is, its commands, its CI; the rules are the Workspace's.
    assert_file "#{atom}/CLAUDE.md", RepoFiles.atom_claude_md(
      gem_name: "tcp_debugger", summary: "TCP Debugger", forge: "github", gem_host: "rubygems.org"
    )
    assert_file "#{atom}/CLAUDE.md" do |content|
      assert content.start_with?("# CLAUDE.md — tcp_debugger\n\nTCP Debugger\n")
      assert_includes content, "`.github/workflows/gempush.yml` is a thin caller of the ATOM CI line `atom-ci/v3`"
      assert_includes content, "publishes the gem to rubygems.org only when every job is green"
    end

    # Its bundle has no rubocop: nothing it says runs it through Bundler.
    Dir.glob("**/*", File::FNM_DOTMATCH, base: File.join(destination_root, atom)).each do |path|
      full = File.join(destination_root, atom, path)
      refute_includes File.read(full).scrub, "bundle exec rubocop", path if File.file?(full)
    end
    # GEN-080: no gem twice, in the Gemfile or between it and the gemspec.
    declared = %w[Gemfile tcp_debugger.gemspec].flat_map do |path|
      File.read(File.join(destination_root, atom, path)).scan(/^\s*(?:gem|\w+\.add_\w*dependency)[ (]+["']([^"']+)["']/).flatten
    end
    assert_includes declared, "rails"
    assert_equal declared.uniq, declared, "expected every gem declared once"

    # Content only: no git repository, no file outside the ATOM's folder (no host Gemfile entry).
    assert_no_directory "#{atom}/.git"
    assert_equal ["tcp_debugger"], Dir.children(destination_root)
    assert_includes output, "content only: no git repository, no remote, no app uses it yet."
    assert_includes output, "cd tcp_debugger && #{TEST_COMMANDS.join(' && ')}\n"
    assert_file "#{atom}/CLAUDE.md" do |content|
      TEST_COMMANDS.each { |command| assert_match(/^#{Regexp.escape(command)}(\s+#|$)/, content) }
    end
    assert_includes output, 'an app uses it as gem "tcp_debugger", "~> <major.minor>".'
    # GEN-086: what to register on RubyGems before the first release, with the exact values.
    assert_includes output.gsub(/\s+/, " "),
      "register a GitHub Actions pending trusted publisher on https://rubygems.org/profile/oidc/pending_trusted_publishers: " \
      "gem name tcp_debugger, repository owner example, repository name tcp_debugger, " \
      "workflow repository gabrieletassoni/thecore, workflow file atom-ci.yml, no environment. " \
      "Then put the ID that page shows for your account as `rubygems-owner: \"<ID>\"` under `with:` " \
      "in .github/workflows/gempush.yml: RubyGems creates a new gem only for a named owner."

    assert_generated_atom_passes_line_test(atom)
    # Without a lockfile the ATOM resolves the newest Rails its gemspec allows: 8.1, never 8.2.
    assert_match(/^    rails \(8\.1\.\d/, File.read(File.join(destination_root, atom, "Gemfile.lock")))
  end

  # ADR 0012: a --with dependency is declared at `~> X.Y` of the version the host resolves, and the
  # Dummy app gets the host pieces Devise and CanCanCan expect. A private --gem-host publishes there.
  test "GEN-039, GEN-041, GEN-045, GEN-046, GEN-086 --with=thecore_backend_commons depends on the host's resolved version and its suite passes" do
    # The fixture host lockfile, not this suite's own: the Dummy app declares only this gem, so its
    # bundle resolves no Thecore ATOM (thecore ADR 0012/0014). 3.16.0 is published on RubyGems, so
    # the generated ATOM's own `bundle install` resolves it for real. The host app is the
    # Workspace's apps/host, its lockfile named by --lockfile.
    write_host_lockfile!(HOST_LOCKFILE)
    requirement = "~> 3.16"

    output = run_generator ["tcp_debugger", "--with=thecore_backend_commons", "--lockfile=../apps/host/Gemfile.lock",
      "--gem-host=https://gems.example.com/"] + NON_INTERACTIVE_ARGS + ["--forge=gitlab"]

    atom = "tcp_debugger"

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

    # --forge=gitlab: only the GitLab caller, publishing to the private server, licence gate blocking.
    assert_no_directory "#{atom}/.github"
    assert_file "#{atom}/.gitlab-ci.yml" do |content|
      assert_equal({
        "include" => [{ "remote" => "#{LINE}/ci/versions.yml" }, { "remote" => "#{LINE}/ci/gitlab/atom-ci.yml" }],
        "variables" => { "ATOM_CI_PUBLISH_TARGET" => "https://gems.example.com/", "ATOM_CI_LICENCE_GATE" => "blocking" },
      }, YAML.safe_load(content))
    end
    assert_file "#{atom}/CLAUDE.md", /^`\.gitlab-ci\.yml` is a thin caller .*publishes the gem to gems\.example\.com only/m
    assert_includes output, 'source "https://gems.example.com/" do'
    refute_match(/trusted publisher/, output, "GEN-086: a private gem server keeps its key")
    assert_equal ["tcp_debugger"], Dir.children(destination_root)

    assert_generated_atom_passes_line_test(atom)
  end

  test "GEN-039 --with rejects a name the host's bundle doesn't resolve, before creating anything" do
    write_host_lockfile!(HOST_LOCKFILE)

    error = assert_raises(Thor::Error) do
      run_generator ["tcp_debugger", "--with=thecore_backend_commons,thecore_nope",
                     "--lockfile=../apps/host/Gemfile.lock"] + NON_INTERACTIVE_ARGS, debug: true
    end
    assert_equal "Not resolved by #{HOST_LOCKFILE}: thecore_nope. Add each Thecore ATOM to the host app first " \
                 "(thecore ADR 0012), or check the name.", error.message
    assert_no_directory "tcp_debugger"
  end

  test "GEN-039 --with needs a host app's Gemfile.lock (--lockfile) to know the resolved versions" do
    error = assert_raises(Thor::Error) do
      run_generator ["tcp_debugger", "--with=thecore_backend_commons"] + NON_INTERACTIVE_ARGS, debug: true
    end
    assert_equal "#{File.join(destination_root, 'Gemfile.lock')} not found: --with needs a host app's resolved " \
                 "versions (--lockfile), run bundle install there first.", error.message
    assert_no_directory "tcp_debugger"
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

  test "GEN-049 without rubocop in the bundle nor installed, says to autocorrect the ATOM before the first push" do
    generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], {}, destination_root: destination_root)

    out = capture(:stdout) do
      Gem.stub(:loaded_specs, {}) do
        Gem::Specification.stub(:find_all_by_name, []) { generator.autocorrect_lint }
      end
    end

    assert_match(/rubocop and rubocop-rails are not installed: run `rubocop -A` in tcp_debugger before the first push/, out)
  end

  test "GEN-049 offences rubocop can't autocorrect leave a yellow status" do
    generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], {}, destination_root: destination_root)
    command = nil

    out = capture(:stdout) do
      generator.stub(:run, ->(line, *) { command = line; false }) { generator.autocorrect_lint }
    end

    assert_match(/ -A --format quiet --config \S+\.yml\z/, command)
    assert_match(/rubocop left offences in tcp_debugger: fix them before the first push/, out)
  end

  test "GEN-044 the inventory's version is read in either quote style" do
    generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], {}, destination_root: destination_root)
    path = File.join(destination_root, "tcp_debugger", "lib", "tcp_debugger", "version.rb")
    FileUtils.mkdir_p(File.dirname(path))

    [%("0.1.0"), "'0.1.0'"].each do |quoted|
      File.write(path, "module TcpDebugger\n  VERSION = #{quoted}\nend\n")
      assert_equal "0.1.0", generator.send(:atom_version)
    end
  end

  test "GEN-049 rubocop comes from the running bundle, else from the installed gems at the line's version" do
    generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], {}, destination_root: destination_root)
    bundled = { "rubocop" => :spec, "rubocop-rails" => :spec }
    rubocop = Gem::Specification.new { |spec| spec.name = "rubocop"; spec.version = RepoFiles::RUBOCOP_VERSION }
    other = Gem::Specification.new { |spec| spec.name = "rubocop"; spec.version = "1.0.0" }
    rails = Gem::Specification.new { |spec| spec.name = "rubocop-rails"; spec.version = RepoFiles::RUBOCOP_RAILS_VERSION }
    command = lambda do |loaded, installed|
      Gem.stub(:loaded_specs, loaded) do
        Gem::Specification.stub(:find_all_by_name, ->(name) { installed.fetch(name, []) }) do
          Gem.stub(:bin_path, ->(*args) { "/gems/#{args.join('-')}" }) { generator.send(:rubocop_command) }
        end
      end
    end

    assert_equal "BUNDLE_GEMFILE=#{Shellwords.escape(Bundler.default_gemfile.to_s)} bundle exec rubocop",
      command.call(bundled, {})
    assert_equal "env -u BUNDLE_GEMFILE -u RUBYOPT #{Shellwords.join([Gem.ruby, '/gems/rubocop-rubocop-1.93.0'])}",
      command.call({}, { "rubocop" => [other, rubocop], "rubocop-rails" => [rails] })
    assert_equal "env -u BUNDLE_GEMFILE -u RUBYOPT #{Shellwords.join([Gem.ruby, '/gems/rubocop-rubocop'])}",
      command.call({}, { "rubocop" => [other], "rubocop-rails" => [rails] })
    assert_nil command.call({}, { "rubocop" => [rubocop] })
  end

  # Each half of the condition on its own: the forge and the gem server.
  test "GEN-086 only a RubyGems ATOM on GitHub is told to register a trusted publisher" do
    { { forge: "github", gem_host: "rubygems.org" } => true,
      { forge: "github", gem_host: "gems.example.com" } => false,
      { forge: "gitlab", gem_host: "rubygems.org" } => false }.each do |choice, told|
      options = { non_interactive: true, summary: "TCP Debugger", description: "Debugs", author: "Alchemic IT",
                  email: "dev@alchemic.it", url: "https://github.com/example/tcp_debugger" }.merge(choice)
      generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], options, destination_root: destination_root)

      out = capture(:stdout) do
        generator.collect_metadata
        generator.print_next_steps
      end

      assert_includes out, "tcp_debugger is in"
      assert_equal told, out.include?("trusted publisher"), choice.inspect
    end
  end

  test "GEN-038 interactively each field and the forge are asked until valid" do
    generator = Thecore::Generators::AtomGenerator.new(["tcp_debugger"], {}, destination_root: destination_root)
    answers = ["TCP Debugger", "Debugs", "Alchemic IT", "not-an-email", "dev@example.com", "ftp://x",
               "https://example.com", "gitlab"]
    questions = []

    out = capture(:stdout) do
      Thecore::Generators::TtyDetection.stub(:real_tty?, true) do
        generator.stub(:ask, ->(question, *) { questions << question; answers.shift }) { generator.collect_metadata }
      end
    end

    assert_empty answers
    assert_equal "Which forge will host the ATOM (its CI is written for it)?", questions.last
    assert_match(/The email is not valid\. Please try again\./, out)
    assert_match(/The url is not valid\. Please try again\./, out)
    assert_equal "gitlab", generator.instance_variable_get(:@forge)
    assert_equal "dev@example.com", generator.instance_variable_get(:@email)
  end

  test "GEN-036 --gem-host accepts only a host name, not a path" do
    error = assert_raises(Thor::Error) do
      run_generator ["tcp_debugger", "--gem-host=gems.example.com/private"] + NON_INTERACTIVE_ARGS, debug: true
    end
    assert_match(/--gem-host/, error.message)
    assert_no_directory "tcp_debugger"
  end

  # The thecore-atom executable, as `thecore-workspace add-atom --new` runs it: from the Workspace's
  # atoms/ folder, in its own process, with the network unreachable for every Ruby process it starts
  # (#57: nothing is fetched while generating, the line's rubocop base included, and the ATOM is
  # autocorrected all the same). Also the underscored name (GEN-037), free text written as given
  # (GEN-048, GEN-051) and the ignore list (GEN-047), without the line's suite.
  test "GEN-075, GEN-076, GEN-037, GEN-040, GEN-045, GEN-047, GEN-048, GEN-051, GEN-053 thecore-atom creates ./NAME offline, content only" do
    # rubocop keeps its download of the line's base in its cache root: an empty one, so it would download.
    cache = File.join(WORKSPACE, "rubocop_cache")
    FileUtils.rm_rf(cache)
    log = File.join(WORKSPACE, "offline.log")
    FileUtils.rm_f(log)
    offline = { "OFFLINE_LOG" => log, "RUBYOPT" => "-r#{File.join(GEM_ROOT, 'test/support/offline.rb')} #{ENV.fetch('RUBYOPT', '')}",
                "RUBOCOP_CACHE_ROOT" => cache, "XDG_CACHE_HOME" => cache }
    args = ["my-atom", "--non-interactive", %(--summary=Sum \\0 with "q" \#{x}), "--description=Probe",
            %(--author=A \\1 "B"), "--email=a@b", "--url=https://example.com/my_atom", "--forge=gitlab"]
    output, status = Open3.capture2e(offline,
      Gem.ruby, "-I", File.join(GEM_ROOT, "lib"), File.join(GEM_ROOT, "exe", "thecore-atom"), *args,
      chdir: destination_root)

    assert status.success?, output
    atom = File.join(destination_root, "my_atom")
    assert_equal ["my_atom"], Dir.children(destination_root), output
    assert File.exist?(File.join(atom, "my_atom.gemspec")), output
    assert File.exist?(File.join(atom, "test", "dummy", "config", "boot.rb"))
    refute File.exist?(File.join(atom, ".git")), "expected no git repository"
    refute File.exist?(File.join(atom, "Gemfile.lock")), "expected no bundle while generating"
    assert_includes File.read(File.join(atom, "lib", "my_atom.rb")), %(# Sum \\0 with "q" \#{x}\nmodule MyAtom)
    assert_match(/^Copyright \d{4} A \\1 "B"$/, File.read(File.join(atom, "MIT-LICENSE")))
    spec = Gem::Specification.load(File.join(atom, "my_atom.gemspec"))
    assert_equal [%(A \\1 "B")], spec.authors
    assert_equal %(Sum \\0 with "q" \#{x}), spec.summary
    assert_equal ["MIT"], spec.licenses
    assert_equal Gem::Requirement.new(">= 3.3"), spec.required_ruby_version
    assert File.exist?(File.join(atom, ".gitlab-ci.yml"))
    refute File.exist?(File.join(atom, ".github"))
    assert_equal RepoFiles.database_yml, File.read(File.join(atom, "test/dummy/config/database.yml"))
    entries = File.read(File.join(atom, ".gitignore")).lines.map(&:strip)
    assert_includes entries, "/.env*"
    assert_includes entries, "/test/dummy/config/*.key"
    refute File.exist?(log), "expected no connection attempt, got:\n#{File.read(log) if File.exist?(log)}"
    refute_match(/rubocop left offences|not installed/, output)
    assert_match(/^# frozen_string_literal: true$/, File.read(File.join(atom, "lib", "my_atom.rb")))
    assert_match(/VERSION = '0\.1\.0'/, File.read(File.join(atom, "lib", "my_atom", "version.rb")))
    assert_empty Dir.glob(".rubocop-https*", File::FNM_DOTMATCH, base: atom)
  end

  test "GEN-075 the gem ships the thecore-atom executable" do
    spec = Gem::Specification.load(File.join(GEM_ROOT, "thecore_generators.gemspec"))

    assert_equal ["thecore-atom"], spec.executables
    assert_includes spec.files, "exe/thecore-atom"
    assert File.executable?(File.join(GEM_ROOT, "exe", "thecore-atom"))
  end

  private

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
  def write_host_lockfile!(path = File.join(destination_root, "Gemfile.lock"))
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, <<~LOCK)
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

  # The standard database.yml of a generated Rails root, rendered the way Rails does (ERB, then YAML)
  # in a clean Ruby process from that root, with no Rails loaded and no DATABASE_URL.
  def rendered_database_yml(rails_root)
    script = "require 'erb'; require 'yaml'; require 'json'; " \
             "print YAML.safe_load(ERB.new(File.read('config/database.yml')).result, aliases: true).to_json"
    stdout, stderr, status = Bundler.with_unbundled_env do
      Open3.capture3({ "DATABASE_URL" => nil }, Gem.ruby, "-e", script, chdir: rails_root)
    end
    assert status.success?, "rendering #{rails_root}/config/database.yml failed:\n#{stderr}"
    JSON.parse(stdout)
  end

  # The freshly generated ATOM passes its own suite, untouched, on PostgreSQL, run the way the
  # ATOM CI line's test job (ci/bin/test on atom-ci/v3) runs it: `bundle install` in the ATOM's
  # own bundle (outside this gem's), then its test database and `rake test`, with the very commands the
  # next steps and the ATOM's CLAUDE.md print. A DATABASE_URL naming an unreachable server is set, as a
  # devcontainer may have one of a host app: the commands never use it (#55), the server is the PG*
  # one and the database tcp_debugger_test.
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
    env = { "BUNDLE_GEMFILE" => File.join(atom_path, "Gemfile"), "JUNIT_REPORT_DIR" => nil,
            "DATABASE_URL" => "postgres://nobody@127.0.0.1:1/host_app_dev" }
    output = TEST_COMMANDS.map do |command|
      output, status = Bundler.with_unbundled_env { Open3.capture2e(env, command, chdir: atom_path) }
      assert status.success?, "`#{command}` failed in the generated ATOM:\n#{output}"
      output
    end.last
    assert_match(/[1-9]\d* runs, \d+ assertions, 0 failures, 0 errors, 0 skips/, output, "the ATOM's own tests didn't run")

    # As the line runs it: the same suite writes the JUnit report the release keeps.
    junit_dir = File.join(atom_path, "tmp", "junit")
    output, status = Bundler.with_unbundled_env do
      Open3.capture2e(env.merge("JUNIT_REPORT_DIR" => junit_dir), RepoFiles::ATOM_RUN_TESTS, chdir: atom_path)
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
end
