require "test_helper"
require "generators/thecore/repo_files"
require "generators/thecore/line_rubocop"
require "open3"
require "tmpdir"
require "json"
require "yaml"
require "uri"
require "net/http"

# The App application template (thecore_generators#17/#57, ADR 0005 in the thecore repo) is a Rails
# application template, not a Thor::Group generator: its only real entry point is `rails new -m`, so
# this is the one seam it's tested through, a real `rails new` subprocess against a scratch tmp
# directory, asserting on the resulting file tree. A real subprocess (not an in-process
# Rails::Generators::AppGenerator.start call) is used deliberately: this suite already boots a full
# Rails::Application (test/dummy) in-process, and a second, unrelated `rails new` sharing that process
# is an unnecessary risk.
#
# Offline (#57: nothing is fetched while generating): every `rails new` runs with test/support/offline.rb
# preloaded, so any TCP connection from it, the template or a process they start fails; `--skip-bundle`
# and the declined installer chain keep the bundle out of it.
class AppTemplateTest < ActiveSupport::TestCase
  TEMPLATE_PATH = File.expand_path("../../lib/templates/app_template.rb", __dir__)
  OFFLINE = File.expand_path("../support/offline.rb", __dir__)
  RepoFiles = Thecore::Generators::RepoFiles
  LINE = "https://raw.githubusercontent.com/gabrieletassoni/thecore/atom-ci/v3".freeze
  # Every job of the ATOM CI line a host app runs on GitHub: the host test workflow, and the line's
  # scripts for the rest (thecore ADR 0011).
  GITHUB_LINE_JOBS = {
    "lint" => "lint", "security" => "security", "practices" => "practices", "pins" => "pins",
    "sbom" => "sbom", "licences" => "licences"
  }.freeze
  # The ATOMs a host app pins (the line's ci/atom-gems.txt), each `~> MAJOR.MINOR` (thecore#54).
  ATOM_PINS = %w[model_driven_api thecore_ui_rails_admin thecore_backend_commons thecore_background_jobs
                 thecore_auth_commons thecore_generators].freeze
  # What a new app must not have (#57): the Workspace owns the devcontainer, the gem the template.
  FORBIDDEN = %w[.devcontainer .thecore-template-version vendor/submodules vendor/external .github/dependabot.yml
                 .github/workflows/security.yml bin/ci config/ci.rb Dockerfile bin/docker-entrypoint AGENTS.md].freeze

  test "GEN-062, GEN-063, GEN-064, GEN-065, GEN-066, GEN-067, GEN-071, GEN-076, GEN-077, GEN-080 rails new -m writes a Thecore app " \
       "with the GitHub CI of the line, offline" do
    Dir.mktmpdir do |dir|
      app_path = File.join(dir, "sample_app")

      stdout, stderr, status = spawn_rails_new(app_path, chdir: dir, forge: "github")
      assert status.success?, "`rails new -m app_template.rb` failed:\n#{stdout}\n#{stderr}"

      assert_gemfile_practices(app_path)
      assert_boot_pieces(app_path)
      assert_thecore3_runtime_practices(app_path)
      assert_same_as_rails_skip_switches(app_path)
      assert_repo_files(app_path, "github", "MIT")
      assert_autocorrects_offline(app_path)
      assert_no_connection_attempt(dir)

      github = YAML.safe_load(File.read(File.join(app_path, ".github/workflows/ci.yml")))
      triggers = github.fetch(true, github["on"])
      assert_equal({ "branches" => ["release/3"] }, triggers["pull_request"])
      assert triggers.key?("push") && triggers["push"].nil?, "expected every push to run the line"
      assert_equal [{ "cron" => "0 4 * * *" }], triggers["schedule"], "expected the nightly"
      assert_equal({ "contents" => "read" }, github["permissions"])
      assert_equal({ "ATOM_CI_LINE_REF" => "atom-ci/v3", "ATOM_CI_SBOM_APP_NAME" => "sample_app",
                     "ATOM_CI_SBOM_APP_LICENCE" => "MIT", "ATOM_CI_SBOM_SUPPLIER" => "${{ github.repository_owner }}" },
        github["env"])
      jobs = github["jobs"]
      assert_equal %w[test lint security practices pins sbom licences nightly-security-reports], jobs.keys
      assert_equal({ "uses" => "gabrieletassoni/thecore/.github/workflows/host-test.yml@atom-ci/v3" }, jobs["test"])
      GITHUB_LINE_JOBS.each do |job, script|
        steps = jobs[job]["steps"]
        checkout = steps.find { |step| step["name"] == "Check out the ATOM CI line" }
        assert_equal({ "repository" => "gabrieletassoni/thecore", "ref" => "${{ env.ATOM_CI_LINE_REF }}", "path" => ".atom-ci" },
          checkout["with"], job)
        assert_includes steps.pluck("run"), ".atom-ci/ci/bin/versions-to-output >> \"$GITHUB_ENV\"", job
        assert_includes steps.pluck("run"), ".atom-ci/ci/bin/#{script}", job
        refute jobs[job].key?("continue-on-error"), "expected #{job} to block"
      end
      assert_equal({ "ATOM_CI_LICENCE_GATE" => "blocking" }, jobs["licences"]["env"])
      assert_includes jobs["nightly-security-reports"]["steps"].pluck("run"), ".atom-ci/ci/bin/security-reports"
      refute File.exist?(File.join(app_path, ".gitlab-ci.yml")), "expected only the chosen forge's CI"
    end
  end

  test "GEN-065, GEN-066, GEN-076, GEN-077 with GitLab and a proprietary licence, the GitLab CI of the line, offline" do
    Dir.mktmpdir do |dir|
      app_path = File.join(dir, "other-app")

      stdout, stderr, status = spawn_rails_new(app_path, chdir: dir, forge: "gitlab",
        extra_env: { "THECORE_APP_TEMPLATE_LICENCE" => "proprietary" })
      assert status.success?, "`rails new -m app_template.rb` failed:\n#{stdout}\n#{stderr}"

      assert_repo_files(app_path, "gitlab", RepoFiles::PROPRIETARY_LICENCE)
      refute File.exist?(File.join(app_path, "MIT-LICENSE")), "expected no MIT licence for a proprietary app"
      refute File.exist?(File.join(app_path, ".github")), "expected only the chosen forge's CI"

      gitlab = YAML.safe_load(File.read(File.join(app_path, ".gitlab-ci.yml")))
      assert_equal [{ "remote" => "#{LINE}/ci/versions.yml" }, { "remote" => "#{LINE}/ci/gitlab/host-test.yml" },
                    { "remote" => "#{LINE}/ci/gitlab/host-security.yml" }], gitlab["include"]
      assert_equal "$ATOM_CI_JOB_IMAGE", gitlab["image"]
      line = gitlab[".atom-ci-line"]
      assert_equal({ "ATOM_CI_SBOM_APP_NAME" => "other-app", "ATOM_CI_SBOM_APP_LICENCE" => "LicenseRef-Bancolini-Proprietary",
                     "ATOM_CI_SBOM_SUPPLIER" => "$CI_PROJECT_ROOT_NAMESPACE" }, line["variables"])
      assert_match(%r{git -C \.atom-ci fetch --quiet --depth 1 https://github\.com/gabrieletassoni/thecore\.git "\$ref"},
        line["before_script"].join)
      { "lint" => "lint", "sbom" => "sbom", "licences" => "licences" }.each do |job, script|
        assert_equal ".atom-ci-line", gitlab[job]["extends"], job
        assert_equal [".atom-ci/ci/bin/#{script}"], gitlab[job]["script"], job
        refute gitlab[job].key?("allow_failure"), "expected #{job} to block"
      end
      assert_equal({ "ATOM_CI_LICENCE_GATE" => "blocking" }, gitlab["licences"]["variables"])

      # The line's ref the before_script reads is the one of the versions.yml include.
      ref_script = line["before_script"].join[/ref="\$\(sed -nE '([^']+)'/, 1]
      ref, = Open3.capture2("sed", "-nE", ref_script, File.join(app_path, ".gitlab-ci.yml"))
      assert_equal "atom-ci/v3", ref.lines.first.to_s.strip
      assert_no_connection_attempt(dir)
    end
  end

  # Seam S3: the installer chain for real, as "Create App" runs it
  # (THECORE_APP_TEMPLATE_RUN_INSTALLERS=true): a real bundle and every installer, then the
  # generated app migrates, passes its own tests and eager-loads. Defined only when
  # THECORE_REAL_INSTALL=1 (opt-in, never a skip in the default suite): it needs the network,
  # a PostgreSQL server (PG* variables) and this gem's Rails installed globally (`rails
  # _<version>_ new`, outside this gem's bundle, so the app's own `bundle install` resolves its
  # own Gemfile). Nothing runs with
  # DATABASE_URL, which in the devcontainer names the host app's development database.
  if ENV["THECORE_REAL_INSTALL"] == "1"
    test "GEN-066, GEN-070, GEN-080, GEN-081, GEN-084, GEN-085 with installers the app migrates, passes its tests and eager-loads" do
      Dir.mktmpdir do |dir|
        app_path = File.join(dir, "thecore_s3_app")
        env = {
          "THECORE_APP_TEMPLATE_NON_INTERACTIVE" => "1",
          "THECORE_APP_TEMPLATE_FORGE" => "github",
          "THECORE_APP_TEMPLATE_LICENCE" => "MIT",
          "THECORE_APP_TEMPLATE_RUN_INSTALLERS" => "true",
          "DATABASE_URL" => nil,
          "RAILS_ENV" => nil,
          "JUNIT_REPORT_DIR" => nil # this suite's own CI report, never the generated app's
        }
        run = lambda do |*command, chdir:, extra: {}|
          out, status = Bundler.with_unbundled_env { Open3.capture2e(env.merge(extra), *command, chdir: chdir) }
          assert status.success?, "`#{command.join(" ")}` failed:\n#{out}"
          out
        end

        run.call("rails", "_#{Rails.version}_", "new", app_path, "--database=postgresql", "--skip-git", "--quiet",
          "-m", TEMPLATE_PATH, chdir: dir)
        assert_match(%r{^\s*require ["']devise/orm/active_record["']},
          File.read(File.join(app_path, "config/initializers/devise.rb")),
          "expected devise:install to write the ActiveRecord ORM hook, not this gem's generator ORM")

        test_env = { "RAILS_ENV" => "test" }
        begin
          run.call("bin/rails", "db:create", "db:migrate", chdir: app_path, extra: test_env)
          output = run.call("bin/rails", "test", chdir: app_path, extra: test_env)
          # The template's health check test: the app boots with every Thecore engine.
          assert_match(/[1-9]\d* runs, \d+ assertions, 0 failures, 0 errors/, output)
          # GEN-080: rails_admin:install lists sassc-rails again, and no installer leaves a duplicate.
          assert_every_gem_once(app_path)
          assert_no_match(/more than once/, run.call("bundle", "check", chdir: app_path))
          # After the bundle: the lock carries every gem's checksum (the line's SBOM reads them) and
          # rubocop autocorrected Rails' and the installers' files to the line's cops.
          assert_match(/^CHECKSUMS$/, File.read(File.join(app_path, "Gemfile.lock")))
          run.call("bin/rails", "runner", "Rails.application.eager_load!", chdir: app_path, extra: test_env)
          # The Thecore 3 runtime after a real bundle and every installer (ADR 0017 in thecore):
          # Solid Queue and Solid Cable arrive through the Thecore ATOMs; Solid Cache, Kamal,
          # Thruster, Sidekiq and Redis are nowhere in the lock, on disk or referenced anywhere.
          assert_thecore3_runtime_practices(app_path)
          locked = Bundler::LockfileParser.new(File.read(File.join(app_path, "Gemfile.lock"))).specs.map(&:name)
          assert_empty locked & RAILS8_RUNTIME_GEMS, "expected none of #{RAILS8_RUNTIME_GEMS} in the lock"
          assert_empty locked & NO_REDIS_RUNTIME_GEMS, "expected none of #{NO_REDIS_RUNTIME_GEMS} in the lock"
          assert_empty locked.grep(/\Asidekiq/), "expected no Sidekiq gem in the lock"
          assert_equal THECORE3_RUNTIME_GEMS, locked & THECORE3_RUNTIME_GEMS, "expected #{THECORE3_RUNTIME_GEMS} in the lock"
          # thecore_background_jobs:install wrote the worker's command and the test-env switch.
          jobs = File.join(app_path, "bin/jobs")
          assert File.executable?(jobs), "expected an executable bin/jobs (thecore_background_jobs:install)"
          assert_match(/SolidQueue::Cli\.start/, File.read(jobs))
          test_rb = File.read(File.join(app_path, "config/environments/test.rb"))
          assert_includes test_rb, REDIS_IMPORT_SWITCH, "expected the first-boot Redis import off in tests"
          leftovers = Dir.glob("**/*", File::FNM_DOTMATCH, base: app_path).reject do |f|
            f.start_with?("log/", "tmp/", "storage/", ".git/") || f == "Gemfile.lock" ||
              File.directory?(File.join(app_path, f))
          end.select do |f|
            text = File.read(File.join(app_path, f)).scrub
            text = text.sub(REDIS_IMPORT_SWITCH, "") if f == "config/environments/test.rb"
            text.match?(/solid_cache|kamal|thrust|sidekiq|redis/i)
          end
          assert_empty leftovers, "expected no file to reference Solid Cache, Kamal, Thruster, Sidekiq or Redis"
          assert_generated_actions_work(run, app_path, test_env)
          # Production boots on Solid Queue (set by thecore_background_jobs) and Solid Cable, one
          # database, no REDIS_URL. The Thecore engines read their settings at boot, so it connects
          # to this test's own throwaway test database, never another one.
          prod = run.call("bin/rails", "runner",
            'print [ActiveJob::Base.queue_adapter_name, ActionCable.server.config.cable["adapter"], ' \
            'ActiveRecord::Base.configurations.configs_for(env_name: "production").map(&:name)].inspect',
            chdir: app_path, extra: { "RAILS_ENV" => "production", "SECRET_KEY_BASE_DUMMY" => "1",
                                      "REDIS_URL" => nil, "DATABASE_URL" => s3_database_url(app_path) })
          assert_includes prod, '["solid_queue", "solid_cable", ["primary"]]'

          # A page with the app's own layout renders (its stylesheet resolves in Sprockets).
          rendered = run.call("bin/rails", "runner",
            'print ApplicationController.render(inline: "s3-ok", layout: "application")',
            chdir: app_path, extra: test_env)
          assert_match(/s3-ok/, rendered)
        ensure
          Bundler.with_unbundled_env { Open3.capture2e(env.merge(test_env), "bin/rails", "db:drop", chdir: app_path) }
        end
      end
    end
  end

  # GEN-081: the three generated actions in a real app. Each `rails generate` boots it with the actions
  # before it; then real users (Devise, CanCanCan) see their links, and open them, only when allowed. The
  # actions come from the thecore_generators the app bundles, checked to be this checkout's version of them.
  def assert_generated_actions_work(run, app_path, test_env)
    # The gem is in the development group: that environment, on this test's own throwaway database.
    generate_env = { "RAILS_ENV" => "development", "DATABASE_URL" => s3_database_url(app_path) }
    %w[root member collection].each do |kind|
      run.call("bin/rails", "generate", "thecore:#{kind}_action", "ping_#{kind}", chdir: app_path, extra: generate_env)
      template = File.expand_path("../../lib/generators/thecore/#{kind}_action/templates/action.rb.tt", __dir__)
      assert_equal File.read(template).gsub("<%= file_name %>", "ping_#{kind}"),
        File.read(File.join(app_path, "config/#{kind}_actions/ping_#{kind}.rb")),
        "the app bundles another thecore_generators: build and install this checkout's gem first"
    end
    assert_generated_model_passes(run, app_path, test_env, generate_env)
    FileUtils.cp(File.expand_path("../support/generated_actions_app.rb", __dir__),
      File.join(app_path, "test/integration/generated_actions_test.rb"))
    output = run.call("bin/rails", "test", "test/integration/generated_actions_test.rb", chdir: app_path, extra: test_env)
    assert_match(/2 runs, \d+ assertions, 0 failures, 0 errors, 0 skips/, output)
  end

  # GEN-085: a model that references one of a gem's (User, thecore_auth_commons) leaves the app's suite
  # green. GEN-084: what the generators wrote needs no edit to pass the line's cops. GEN-066: the diagram
  # rails-erd writes at every db:migrate in development is ignored.
  def assert_generated_model_passes(run, app_path, test_env, generate_env)
    run.call("bin/rails", "generate", "model", "Stop", "name:string", "user:references", "--non-interactive",
      chdir: app_path, extra: generate_env)
    run.call("bin/rails", "db:migrate", chdir: app_path, extra: generate_env)
    diagrams = Dir.children(app_path).grep(/\Aerd\./)
    assert_not_empty diagrams, "expected db:migrate to write rails-erd's diagram"
    assert_includes File.readlines(File.join(app_path, ".gitignore"), chomp: true), "/erd.*"
    output = run.call("bin/rails", "test", chdir: app_path, extra: test_env)
    assert_match(/[1-9]\d* runs, \d+ assertions, 0 failures, 0 errors/, output)
    run.call("bundle", "exec", "rubocop", chdir: app_path)
  end

  def s3_database_url(app_path)
    URI::Generic.build(
      scheme: "postgres", host: ENV.fetch("PGHOST", "db"), port: ENV.fetch("PGPORT", 5432).to_i,
      userinfo: "#{ENV.fetch("PGUSER", "postgres")}:#{ENV.fetch("PGPASSWORD", "postgres")}",
      path: "/#{File.basename(app_path)}_test"
    ).to_s
  end

  # Rails 8's runtime defaults the Thecore 3 stack replaces (thecore_generators#27, stage 1).
  RAILS8_RUNTIME_GEMS = %w[solid_cache kamal thruster].freeze
  # Solid Queue and Solid Cable are the Thecore 3 runtime (ADR 0017 in thecore, #29), but they
  # come as dependencies of thecore_background_jobs/thecore_backend_commons: never a Gemfile line.
  THECORE3_RUNTIME_GEMS = %w[solid_cable solid_queue].freeze
  # The runtime ADR 0017 retired: no Gemfile line, no lock entry (Sidekiq gems are matched by prefix).
  NO_REDIS_RUNTIME_GEMS = %w[redis redis-namespace].freeze
  # Rails' multi-database Solid files: the Thecore ATOMs keep their config in the gems and their
  # tables in the app's one database, so `rails new`'s `solid_*:install` files never appear.
  # bin/jobs is written by thecore_background_jobs:install, in the installer chain (S3).
  RAILS8_RUNTIME_FILES = %w[
    config/deploy.yml .kamal bin/kamal bin/thrust config/queue.yml config/cache.yml
    config/recurring.yml db/cache_schema.rb db/queue_schema.rb db/cable_schema.rb
  ].freeze
  # The only mention of Redis allowed in a new app: thecore_background_jobs:install's switch that
  # keeps the one-shot import of an old installation's Redis jobs out of the tests.
  REDIS_IMPORT_SWITCH = "  # No first-boot Redis import in tests (thecore_background_jobs).\n" \
                        "  config.thecore_background_jobs.redis_import_at_boot = false\n"

  # thecore_backend_commons:install's cable.yml: the template writes the same file, so the app has
  # it even when the installer chain is declined. Read from that gem's release/3 on GitHub, since
  # this suite's bundle holds only this gem (thecore ADR 0012/0014), never thecore_backend_commons.
  THECORE_BACKEND_COMMONS_CABLE_YML_URL = "https://raw.githubusercontent.com/gabrieletassoni/" \
    "thecore_backend_commons/release/3/lib/generators/thecore_backend_commons/install/templates/cable.yml"

  def thecore_backend_commons_cable_yml
    Net::HTTP.get_response(URI(THECORE_BACKEND_COMMONS_CABLE_YML_URL)).tap do |response|
      assert_kind_of Net::HTTPSuccess, response, "fetching #{THECORE_BACKEND_COMMONS_CABLE_YML_URL} failed"
    end.body
  end

  # A new app runs on the Thecore 3 runtime, not on Rails 8's defaults
  # (ADR 0017 in thecore, #29): jobs on Solid Queue (thecore_background_jobs sets the production
  # adapter), Action Cable on Solid Cable, both in the one production database (a Thecore deploy
  # has one), the Thecore Dockerfile instead of Kamal and Thruster; no Sidekiq, no Redis.
  def assert_thecore3_runtime_practices(app_path)
    gemfile = File.read(File.join(app_path, "Gemfile"))
    (RAILS8_RUNTIME_GEMS + THECORE3_RUNTIME_GEMS + NO_REDIS_RUNTIME_GEMS + %w[connection_pool]).each do |name|
      refute_match(/^\s*gem ["']#{name}["']/, gemfile, "expected no `#{name}` in the Gemfile")
    end
    refute_match(/sidekiq|redis|connection_pool/i, gemfile, "expected no Sidekiq/Redis pin or comment in the Gemfile")
    refute_match(/Use the database-backed adapters|kamal-deploy|basecamp\/thruster/, gemfile,
      "expected the removed gems' comments gone too")
    RAILS8_RUNTIME_FILES.each do |file|
      refute File.exist?(File.join(app_path, file)), "expected no #{file}"
    end

    production = File.read(File.join(app_path, "config/environments/production.rb"))
    refute_match(/solid_cache_store|solid_queue/, production)
    assert_match(/^\s*# config\.cache_store = :mem_cache_store$/, production)
    # Rails 8's skeleton leaves them off; `--skip-kamal` would turn them on. The installation's
    # proxy terminates SSL.
    assert_match(/^\s*# config\.force_ssl = true$/, production)
    assert_match(/^\s*# config\.assume_ssl = true$/, production)
    puma = File.read(File.join(app_path, "config/puma.rb"))
    refute_match(/plugin :solid_queue/, puma)
    # GEN-071 (#56, thecore_devcontainer ADR 0011): the environment decides the workers, never the file.
    refute_match(/^\s*workers\b/, puma)
    assert_match(/^# .*entrypoint sets WEB_CONCURRENCY/, puma)

    database = YAML.safe_load(ERB.new(File.read(File.join(app_path, "config/database.yml"))).result, aliases: true)
    assert_equal %w[adapter encoding max_connections url], database["production"].keys.sort,
      "expected a single production database from DATABASE_URL, not primary/cache/queue/cable"

    cable_yml = File.read(File.join(app_path, "config/cable.yml"))
    assert_equal thecore_backend_commons_cable_yml, cable_yml,
      "expected config/cable.yml to be thecore_backend_commons:install's"
    cable = YAML.safe_load(ERB.new(cable_yml).result, aliases: true)
    assert_equal "solid_cable", cable.dig("production", "adapter")
    refute cable["production"].key?("connects_to"), "expected Solid Cable in the app's one database"
  end

  # The runtime files are exactly what `rails new --skip-solid --skip-kamal --skip-thruster`
  # writes for an app of the same name, except the two SSL lines `--skip-kamal` turns on (a
  # Thecore installation terminates SSL at its proxy), cable.yml, which is Solid Cable's
  # (thecore_backend_commons:install's), not the Redis one `--skip-solid` writes, and database.yml,
  # the Workspace's standard one (GEN-078).
  def assert_same_as_rails_skip_switches(app_path)
    Dir.mktmpdir do |dir|
      reference = File.join(dir, File.basename(app_path))
      stdout, stderr, status = Open3.capture3(
        { "BUNDLE_GEMFILE" => Bundler.default_gemfile.to_s },
        "bundle", "exec", "rails", "new", reference, "--database=postgresql", "--skip-bundle", "--skip-git",
        "--quiet", "--skip-solid", "--skip-kamal", "--skip-thruster", chdir: dir
      )
      assert status.success?, "reference `rails new` failed:\n#{stdout}\n#{stderr}"

      assert_equal File.read(File.join(reference, ".dockerignore")), File.read(File.join(app_path, ".dockerignore")),
        "expected .dockerignore to be what `rails new --skip-solid --skip-kamal --skip-thruster` writes"
      # GEN-071: the only difference is the paragraph on where the workers come from.
      without_workers_note = ->(text) { text.sub(/^#\n# In a Thecore image .*?ADR 0011\)\.\n/m, "") }
      assert_equal File.read(File.join(reference, "config/puma.rb")),
        without_workers_note.call(File.read(File.join(app_path, "config/puma.rb"))),
        "expected config/puma.rb to differ from the skip switches' only in the workers note"
      ssl_on = ->(text) { text.sub(/^  # config\.assume_ssl = true$/, "  config.assume_ssl = true")
        .sub(/^  # config\.force_ssl = true$/, "  config.force_ssl = true") }
      assert_equal File.read(File.join(reference, "config/environments/production.rb")),
        ssl_on.call(File.read(File.join(app_path, "config/environments/production.rb"))),
        "expected production.rb to differ from the skip switches' only in the SSL lines"
      refute File.exist?(File.join(reference, "bin/thrust")), "reference sanity check"
    end
  end

  # thecore_generators#23: non-interactive mode, installer chain declined. Fed empty
  # stdin (not "no\n") specifically to prove the template never reads from stdin at all
  # on this path -- if it fell through to the interactive `yes?` call despite the env
  # vars, this would hang (Open3.capture3 has no timeout) rather than fail cleanly, so
  # an empty-stdin run is a meaningfully stronger assertion than merely checking the
  # exit status afterward.
  #
  # THECORE_APP_TEMPLATE_RUN_INSTALLERS=true is deliberately NOT covered here: that
  # path performs a real `bundle install` plus several `rails generate`/`rails_command`
  # network-touching steps, the same "known non-blocking limitation" already documented
  # for the interactive "yes" path when thecore_generators#17 shipped (see this file's
  # own git history / docs/agents/app-template.md) -- kept as a manual-verification-only path for the same
  # reason, not an oversight.
  test "GEN-069 non-interactively with RUN_INSTALLERS=false the installer chain is skipped, no prompt" do
    Dir.mktmpdir do |dir|
      app_path = File.join(dir, "sample_app")

      stdout, stderr, status = spawn_rails_new(
        app_path, chdir: dir, stdin: "", forge: nil,
        extra_env: {
          "THECORE_APP_TEMPLATE_NON_INTERACTIVE" => "1",
          "THECORE_APP_TEMPLATE_RUN_INSTALLERS" => "false",
          "THECORE_APP_TEMPLATE_FORGE" => "gitlab"
        }
      )
      assert status.success?, "expected a clean run with no stdin needed:\n#{stdout}\n#{stderr}"

      # An empty-stdin `yes?` call would itself resolve to "no" (matching this test's
      # own expected end-state) even without any non-interactive handling at all --
      # so the interactive prompt text's absence, not just the installer chain's, is
      # the one signal that actually distinguishes "the env vars were honored" from
      # "the old interactive path happened to land on the same answer by accident".
      refute_match(/Run `bundle install` and the standard installer generators/, stdout,
        "expected the interactive prompt never printed when THECORE_APP_TEMPLATE_NON_INTERACTIVE is set")

      # devise:install/rails_admin:install/active_storage:install are the installer
      # chain's own first steps -- their absence is the observable proof the chain
      # never ran, since none of the core Gemfile-stack code above this section creates
      # this file on its own.
      refute File.file?(File.join(app_path, "config/initializers/devise.rb")),
        "expected the installer chain to be skipped when THECORE_APP_TEMPLATE_RUN_INSTALLERS=false"
    end
  end

  # GEN-069 (#47, #57): the switches are checked before the template writes anything, so an abort
  # leaves `rails new`'s own skeleton as Rails wrote it.
  test "GEN-069 non-interactively a missing or invalid RUN_INSTALLERS, FORGE or LICENCE aborts before any write" do
    valid = { "THECORE_APP_TEMPLATE_NON_INTERACTIVE" => "1", "THECORE_APP_TEMPLATE_RUN_INSTALLERS" => "false",
              "THECORE_APP_TEMPLATE_FORGE" => "github", "THECORE_APP_TEMPLATE_LICENCE" => "MIT" }
    {
      { "THECORE_APP_TEMPLATE_RUN_INSTALLERS" => nil } =>
        "THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_RUN_INSTALLERS is not -- " \
        "set it to \"true\" or \"false\"",
      { "THECORE_APP_TEMPLATE_RUN_INSTALLERS" => "please" } =>
        'THECORE_APP_TEMPLATE_RUN_INSTALLERS must be "true" or "false", got "please".',
      { "THECORE_APP_TEMPLATE_FORGE" => nil } =>
        "THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_FORGE is not -- set it to " \
        "\"github\" or \"gitlab\" to say which forge's CI the app gets.",
      { "THECORE_APP_TEMPLATE_FORGE" => "bitbucket" } =>
        'THECORE_APP_TEMPLATE_FORGE must be one of github, gitlab, got "bitbucket".',
      { "THECORE_APP_TEMPLATE_LICENCE" => nil } =>
        "THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_LICENCE is not -- set it to " \
        "the SPDX id of the app's licence (e.g. \"MIT\" for a public app) or to \"proprietary\".",
      { "THECORE_APP_TEMPLATE_LICENCE" => "MIT; rm -rf" } =>
        'THECORE_APP_TEMPLATE_LICENCE must be an SPDX licence id or expression, or "proprietary", got "MIT; rm -rf".'
    }.each do |env, message|
      Dir.mktmpdir do |dir|
        app_path = File.join(dir, "sample_app")

        stdout, stderr, status = spawn_rails_new(app_path, chdir: dir, stdin: "", extra_env: valid.merge(env))
        refute status.success?, "expected the template to abort with #{env}"
        assert_includes stdout + stderr, message
        gemfile = File.read(File.join(app_path, "Gemfile"))
        refute_match(/^gem ["'](devise|thecore_generators)["']/, gemfile, "the template edited the Gemfile before aborting")
        assert_match(/^gem ["']propshaft["']/, gemfile)
        %w[config/initializers/00_devise_orm.rb app/models/ability.rb CLAUDE.md .coverage-floor.yml].each do |path|
          refute File.exist?(File.join(app_path, path)), "the template wrote #{path} before aborting"
        end
        assert File.exist?(File.join(app_path, "Dockerfile")), "the template removed Rails' Dockerfile before aborting"
      end
    end
  end

  # GEN-068: an app without Propshaft built for another asset pipeline gets the Sprockets warning.
  # GEN-069: interactively, unset, the forge and the licence are asked after the installers.
  test "GEN-068, GEN-069 the asset pipeline warning; interactively the forge and the licence are asked" do
    Dir.mktmpdir do |dir|
      app_path = File.join(dir, "sample_app")
      stdout, stderr, status = spawn_rails_new(app_path, chdir: dir, stdin: "no\ngitlab\n\nmit\n",
        flags: ["--skip-asset-pipeline"], extra_env: { "THECORE_APP_TEMPLATE_LICENCE" => nil })

      assert status.success?, "`rails new --skip-asset-pipeline` failed:\n#{stdout}\n#{stderr}"
      assert_match(/warning\s+this template assumes --asset-pipeline=sprockets/, stdout)
      assert_includes stdout, "Which forge will host this app (its CI is written for it)? [github, gitlab]"
      assert File.exist?(File.join(app_path, ".gitlab-ci.yml")), stdout
      # The blank answer is asked again, never a silent MIT.
      assert_includes stdout, "Which licence does this app have (an SPDX id such as MIT, or proprietary)?"
      assert_includes stdout, '"" is neither an SPDX id or expression nor `proprietary`'
      assert_match(/ATOM_CI_SBOM_APP_LICENCE: MIT$/, File.read(File.join(app_path, ".gitlab-ci.yml")))
    end
  end

  private

  # Each gem's first accepted release, at or above the one with the fix new apps depend on, and the
  # last refused one: the generated Gemfile must accept the first and refuse the second, so a
  # `bundle update --conservative` from an old lock can't stay below it. An ATOM's floor is a minor
  # (`~> X.Y`, the only pin form the line's pins job accepts, thecore#54). The transitive ones
  # (thecore_auth_commons, thecore_backend_commons, thecore_background_jobs) need their own line.
  GEM_FLOORS = {
    "rails" => %w[8.1.4.1 8.1.4], # the 2026-11-04 security fixes (21 advisories)
    "puma" => %w[7.2.1 7.2.0], # PROXY protocol v1 CVE-2026-47736/47737
    "model_driven_api" => %w[3.14.0 3.13.2], # JSON with include: works on Rails 8.1 (3.13.1: no class instantiated from the path)
    "thecore_auth_commons" => %w[3.7.0 3.6.3], # OAuth takes the identity only from OmniAuth
    "thecore_backend_commons" => %w[3.16.0 3.15.0], # Action Cable on Solid Cable (ADR 0017 stage 2)
    "thecore_background_jobs" => %w[3.3.0 3.2.0], # Solid Queue, every framework job on a polled queue
    "thecore_ui_rails_admin" => %w[3.9.0 3.8.7] # RailsAdmin's User create form answered 500 under Devise 5
  }.freeze

  # GEN-062: the Gemfile stack, its floors and the pin form the line's pins job accepts.
  def assert_gemfile_practices(app_path)
    gemfile = File.read(File.join(app_path, "Gemfile"))
    %w[devise cancancan rails_admin sassc-rails sprockets-rails].each do |gem_name|
      assert_match(/^\s*gem ["']#{Regexp.escape(gem_name)}["']/, gemfile, "expected an active `#{gem_name}` line")
    end
    refute_match(/^gem ["']propshaft["']/, gemfile)
    refute_match(/rubocop-rails-omakase|Omakase/, gemfile, "expected the line's cops, not Rails' omakase style")

    assert_every_gem_once(app_path)

    dsl = Bundler::Dsl.new
    dsl.eval_gemfile(File.join(app_path, "Gemfile"))
    deps = dsl.dependencies.index_by(&:name)
    GEM_FLOORS.each do |name, (fixed, below)|
      assert deps[name], "expected the Gemfile to declare #{name}, to set its floor"
      assert deps[name].requirement.satisfied_by?(Gem::Version.new(fixed)), "expected the Gemfile to accept #{name} #{fixed}"
      refute deps[name].requirement.satisfied_by?(Gem::Version.new(below)), "expected the Gemfile to refuse #{name} #{below}"
    end
    ATOM_PINS.each do |name|
      assert_match(/\A~> \d+\.\d+\z/, deps.fetch(name).requirement.to_s, "expected #{name} pinned `~> MAJOR.MINOR`")
      assert_nil deps[name].source, "expected #{name} from the Gemfile's source, never a path, git or per-gem source"
    end
    assert_equal RepoFiles.thecore_generators_requirement, deps["thecore_generators"].requirement.to_s
    assert_equal [:development], deps["thecore_generators"].groups
    { "rubocop" => "= 1.93.0", "rubocop-rails" => "= 2.38.0" }.each do |name, requirement|
      assert_equal requirement, deps[name].requirement.to_s, "expected #{name} at the line's ci/versions.yml"
      assert_equal [:development, :test], deps[name].groups
    end
    refute deps["image_processing"].requirement.satisfied_by?(Gem::Version.new("1.14.0")),
      "expected image_processing 2.x (GHSA-jm85-wxjw-3vv5)"
    assert deps["ruby-vips"], "expected ruby-vips, image_processing 2's processor"
    rails = deps.fetch("rails")
    { "8.1.4.1" => true, "8.1.5" => true, "8.1.4" => false, "8.2.0" => false }.each do |version, ok|
      assert_equal ok, rails.requirement.satisfied_by?(Gem::Version.new(version)), "rails #{version}"
    end
    %w[thecore_print_commons thecore_tcp_debug thecore_download_documents thecore_dataentry_commons].each do |gem_name|
      assert_match(/^\s*#\s*gem ["']#{Regexp.escape(gem_name)}["'].*#.+/, gemfile,
        "expected `#{gem_name}` listed commented-out with a purpose comment")
    end
  end

  # GEN-080: a gem listed twice makes Bundler warn at every command.
  def assert_every_gem_once(app_path)
    names = File.read(File.join(app_path, "Gemfile")).scan(/^\s*gem ["']([^"']+)["']/).flatten
    assert_equal names.uniq, names, "expected every gem listed once in the Gemfile"
  end

  # GEN-064: what the Thecore engines need before anything can boot the app.
  def assert_boot_pieces(app_path)
    assert_match(%r{^require "devise/orm/active_record"$},
      File.read(File.join(app_path, "config/initializers/00_devise_orm.rb")))
    assert_match(/class Ability\n  include CanCan::Ability\n\n  def initialize\(user\); end/,
      File.read(File.join(app_path, "app/models/ability.rb")))
    assert_match(%r{^//= link_directory \.\./stylesheets \.css$},
      File.read(File.join(app_path, "app/assets/config/manifest.js")))
    layout = File.read(File.join(app_path, "app/views/layouts/application.html.erb"))
    assert_match(/stylesheet_link_tag "application"/, layout)
    assert_match(/class Connection < ActionCable::Connection::Base/,
      File.read(File.join(app_path, "app/channels/application_cable/connection.rb")))
    assert_match(/class Channel < ActionCable::Channel::Base/,
      File.read(File.join(app_path, "app/channels/application_cable/channel.rb")))
  end

  # GEN-065, GEN-066, GEN-077, GEN-078: the files a new repo has from its first commit, all from this
  # gem, and none of what the Workspace owns.
  def assert_repo_files(app_path, forge, licence)
    name = File.basename(app_path)
    read = ->(file) { File.read(File.join(app_path, file)) }

    assert_equal RepoFiles.app_claude_md(app_name: name, forge: forge, licence: licence), read.call("CLAUDE.md")
    assert_includes read.call("CLAUDE.md"), "`#{RepoFiles.app_ci_file(forge)}` runs every job of the ATOM CI line `atom-ci/v3`"
    assert_equal RepoFiles.database_yml, read.call("config/database.yml")
    # GEN-067: the tests' database is never the development one.
    assert_equal ["#{name.tr("-", "_")}_dev", "#{name.tr("-", "_")}_test"], database_names(app_path)
    assert_equal({ "line" => 100, "branch" => 100 }, YAML.safe_load(read.call(".coverage-floor.yml")))
    assert_equal({ "inherit_from" => ["#{LINE}/ci/rubocop.yml"],
                   "Layout/LineLength" => { "Exclude" => ["config/initializers/devise.rb"] } },
      YAML.safe_load(read.call(".rubocop.yml")))
    assert_equal "--ignore-parent-exclusion\n", read.call(".rubocop")
    assert_equal "0.1.0\n", read.call("version")
    assert_match(/get rails_health_check_path\n\n\s+assert_response :success/, read.call("test/integration/health_check_test.rb"))
    if licence == "MIT"
      assert_match(/\ACopyright \d{4} the #{name} authors\n\nPermission is hereby granted/, read.call("MIT-LICENSE"))
    end
    assert File.exist?(File.join(app_path, RepoFiles.app_ci_file(forge))), "expected #{RepoFiles.app_ci_file(forge)}"

    # Rails' own ignore list (also with --skip-git, as the Workspace runs it), then every Thecore repo's.
    entries = read.call(".gitignore").lines.map(&:strip)
    ["/log/*", "/tmp/*", "/config/master.key", "/.env*", "/Gemfile.workspace", "/Gemfile.workspace.lock", "/erd.*",
     ".rubocop-https*", "/.atom-ci/", "Gemfile.atom-ci*", "/coverage/", "/sbom/", "/licences/", "/security-reports/"].each do |entry|
      assert_includes entries, entry
    end

    FORBIDDEN.each { |path| refute File.exist?(File.join(app_path, path)), "expected no #{path} in a new app" }
    refute_match(/raw\.githubusercontent\.com.*samples|THECORE_SAMPLES/, read.call("CLAUDE.md"))
  end

  # GEN-076: what the template's `after_bundle` runs, with this suite's rubocop (the line's versions): the
  # app is lint-clean on the gem's copy of the line's base, with an empty rubocop cache and no network.
  def assert_autocorrects_offline(app_path)
    dir = File.dirname(app_path)
    env = { "BUNDLE_GEMFILE" => Bundler.default_gemfile.to_s, "RUBYOPT" => "-r#{OFFLINE} #{ENV.fetch("RUBYOPT", "")}",
            "OFFLINE_LOG" => File.join(dir, "offline.log"), "RUBOCOP_CACHE_ROOT" => File.join(dir, "rubocop_cache") }
    output, status = Thecore::Generators::LineRubocop.autocorrect(:app) do |arguments|
      Open3.capture2e(env, "bundle exec rubocop #{arguments}", chdir: app_path)
    end
    assert status.success?, "expected no offence left offline:\n#{output}"
    assert_match(/^# frozen_string_literal: true$/, File.read(File.join(app_path, "app/models/application_record.rb")))
    assert_empty Dir.glob(".rubocop-https*", File::FNM_DOTMATCH, base: app_path)
  end

  def assert_no_connection_attempt(dir)
    log = File.join(dir, "offline.log")
    refute File.exist?(log), "expected no connection attempt, got:\n#{File.read(log) if File.exist?(log)}"
  end

  # The development and test databases of the app's database.yml, rendered as Rails renders it (ERB,
  # then YAML) in a clean Ruby process from the app's root.
  def database_names(app_path)
    script = "require 'erb'; require 'yaml'; require 'json'; " \
             "c = YAML.safe_load(ERB.new(File.read('config/database.yml')).result, aliases: true); " \
             "print [c['development']['database'], c['test']['database']].to_json"
    stdout, stderr, status = Bundler.with_unbundled_env do
      Open3.capture3({ "DATABASE_URL" => nil }, Gem.ruby, "-e", script, chdir: app_path)
    end
    assert status.success?, stderr
    JSON.parse(stdout)
  end

  # `chdir` is deliberately the scratch tmp dir, NOT this gem's own root: plain `rails` (railties'
  # exe/rails) walks *up* the directory tree from cwd looking for a `bin/rails` to delegate to before it
  # runs as the `rails new` generator, and this gem may be checked out inside a host app's tree.
  # `BUNDLE_GEMFILE` (rather than cwd) tells Bundler which bundle's `rails` to resolve: the suite's own,
  # which in the ATOM CI line's test job is its Gemfile.atom-ci wrapper, the one with the SimpleCov that
  # the job's RUBYOPT starts in every child Ruby process. test/support/offline.rb joins that RUBYOPT.
  # A connection attempt, refused, is written to <chdir>/offline.log (assert_no_connection_attempt).
  # The forge comes from THECORE_APP_TEMPLATE_FORGE, the licence is MIT; stdin answers the installer question ("no").
  # Options: extra_env (merged over the env above), flags (of `rails new`).
  def spawn_rails_new(app_path, chdir:, forge: nil, stdin: "no\n", **options)
    extra_env = options.fetch(:extra_env, {})
    flags = options.fetch(:flags, %w[--asset-pipeline=sprockets --quiet])
    env = {
      "BUNDLE_GEMFILE" => Bundler.default_gemfile.to_s,
      "RUBYOPT" => "-r#{OFFLINE} #{ENV.fetch("RUBYOPT", "")}",
      "OFFLINE_LOG" => File.join(chdir, "offline.log"),
      "THECORE_APP_TEMPLATE_FORGE" => forge,
      "THECORE_APP_TEMPLATE_LICENCE" => "MIT"
    }.merge(extra_env)

    Open3.capture3(
      env,
      "bundle", "exec", "rails", "new", app_path,
      "--database=postgresql", *flags,
      "--skip-bundle", "--skip-git",
      "-m", TEMPLATE_PATH,
      stdin_data: stdin,
      chdir: chdir
    )
  end
end
