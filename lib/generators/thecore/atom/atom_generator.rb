require "rails/generators/named_base"
require "generators/thecore/tty_detection"
require "generators/thecore/sample_fetcher"
require "shellwords"
require "yaml"

module Thecore
  module Generators
    # `rails generate thecore:atom NAME` (thecore_generators#20, per ADR 0006 in the
    # thecore repo) — a Ruby port of thecore_code_extension's createATOM.js, producing
    # a complete, working ATOM end-to-end from a terminal: no VS Code, no extension
    # required.
    #
    # Unlike every other generator in this gem, AtomGenerator does NOT include
    # Thecore::Generators::AtomAware and takes no --atom=NAME option — creating a
    # *new* ATOM is only ever a host-app-root operation (it makes no sense to run
    # "from inside" an ATOM that doesn't exist yet). destination_root therefore stays
    # fixed at the host app root for the whole generator; every path this class writes
    # is expressed relative to that root via #atom_root ("vendor/submodules/<name>"),
    # not via AtomAware's destination_root-redirection trick.
    #
    # Two Gemfiles are in play here — the host app's own (destination_root/Gemfile)
    # and the freshly-scaffolded ATOM's own (vendor/submodules/<name>/Gemfile) — which
    # is why Rails::Generators::Actions#gem (used once, in #add_gem_to_host_gemfile)
    # can't be reused for the ATOM's own Gemfile: #gem's own implementation always
    # writes through `in_root { ... }`, and Thor::Actions#in_root is hardcoded to
    # `@destination_stack.first` (the *original* destination_root), not whatever
    # #inside might currently have pushed — so it can never be redirected to a nested
    # path. The ATOM's own Gemfile is instead mutated via plain #append_to_file calls
    # against an explicit relative path.
    class AtomGenerator < Rails::Generators::NamedBase
      class_option :non_interactive, type: :boolean, default: false,
        desc: "Skip all interactive prompts; every required value must be supplied " \
              "via --summary/--description/--author/--email/--url, and the " \
              "API/Admin dependency choice defaults to included unless " \
              "--skip-api-admin-deps is also passed"
      class_option :summary, type: :string, default: nil,
        desc: "The ATOM's one-line summary (required with --non-interactive)"
      class_option :description, type: :string, default: nil,
        desc: "The ATOM's longer description (required with --non-interactive)"
      class_option :author, type: :string, default: nil,
        desc: "The ATOM's author name (required with --non-interactive)"
      class_option :email, type: :string, default: nil,
        desc: "The ATOM author's email (required with --non-interactive)"
      class_option :url, type: :string, default: nil,
        desc: "The ATOM's homepage URL (required with --non-interactive)"
      class_option :skip_api_admin_deps, type: :boolean, default: false,
        desc: "Don't add model_driven_api/thecore_ui_rails_admin as dependencies " \
              "(only consulted with --non-interactive; interactively this is its " \
              "own yes/no prompt, default yes)"

      class_option :gem_host, type: :string, default: "rubygems.org",
        desc: "Where the ATOM's gem is published: rubygems.org (the default, as for the base " \
              "thecore_* gems) or a private gem server's host name (e.g. gems.example.com). Sets the " \
              "gemspec's allowed_push_host and the GitLab CI's push target to match"

      source_root File.expand_path("templates", __dir__)

      # Validated the same way as createATOM.js's own six prompts: every field must
      # be present; email must contain "@"; url must start with "http". Order matches
      # the original prompt sequence.
      REQUIRED_STRING_FIELDS = {
        "summary" => ->(v) { !v.to_s.strip.empty? },
        "description" => ->(v) { !v.to_s.strip.empty? },
        "author" => ->(v) { !v.to_s.strip.empty? },
        "email" => ->(v) { v.to_s.include?("@") },
        "url" => ->(v) { v.to_s.start_with?("http") },
      }.freeze

      # This gem's own ADR 0001 floor (matching the App template's already-corrected
      # versions) — not createATOM.js's stale "~> 3.1"/"~> 3.2".
      # model_driven_api 3.13.2: older ones raise FrozenError rendering JSON with `include:` on
      # Rails 8.1 (the App template's floor too).
      MODEL_DRIVEN_API_REQUIREMENTS = ["~> 3.13", ">= 3.13.2"].freeze
      THECORE_UI_RAILS_ADMIN_VERSION = "~> 3.8"
      MINITEST_VERSION = "~> 5.25"
      # Thecore 3 hosts run Rails 7.2 or 8.1 (dual support, ADR 0033 in myapp-acme, private ticket 6091).
      # The ATOM commits no lockfile, so without the upper bound its own bundle (with
      # --skip-api-admin-deps nothing else holds Rails back) would resolve an unsupported 8.2.
      RAILS_REQUIREMENTS = [">= 7.2", "< 8.2"].freeze
      GEM_HOST_PATTERN = /\A[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:\d+)?\z/i

      # Faithful port of templates/createATOM/after_initialize.rb /
      # templates/createATOM/assets.rb in thecore_code_extension — static content,
      # no per-ATOM interpolation, so these are plain constants rather than .tt files.
      AFTER_INITIALIZE_CONTENT = <<~RUBY
        Rails.application.configure do
            config.after_initialize do
                # For example, it can be used to load a root action defined in lib, for example:
                # require 'root_actions/tcp_debug'
            end
        end
      RUBY

      ASSETS_CONTENT = <<~RUBY
        # PLEASE, uncomment if needed.
        # For Example: in the case there's a root action called tcp_debug, add the following lines to include css and javascripts for auto loading:
        # Rails.application.config.assets.precompile += %w(
        #   main_tcp_debug.js
        #   main_tcp_debug.css
        # )
      RUBY

      # The base ATOMs' gempush.yml (thecore_generators#26, private ticket 6088 in myapp-acme): every push
      # and pull request on release/3 runs the test suite on PostgreSQL 15 (never SQLite), and a
      # push publishes only after it is green (`needs: test`). The publish job pushes the gem
      # first and tags it after, so a failed push leaves no tag and re-running the workflow
      # retries it; `version_exists` (from the version's tag) skips a version already published.
      # A push that worked before a failed tag push is not repeated on the rerun (the gem
      # host refuses the same version twice): the publish step skips a version the host already
      # has, and the tag and the release follow (private ticket 6259 in myapp-acme).
      # The JUnit report of the green run is attached to the version's GitHub release, the
      # published version's test evidence. The publish step itself (#gempush_yml) depends on
      # --gem-host. Started from createATOM.js's addCICDFiles, whose two bugs (an unmatched `)`
      # in the version awk, `version_exists` never set) thecore_generators#20 fixed.
      GEMPUSH_TEST_AND_CHECK = <<~YAML
        name: Test and publish

        on:
          push:
            branches: [ release/3 ]
          pull_request:
            branches: [ release/3 ]

        jobs:
          test:
            name: Test suite
            runs-on: ubuntu-latest

            services:
              postgres:
                image: postgres:15-bookworm
                env:
                  POSTGRES_PASSWORD: postgres
                ports:
                  - 5432:5432
                options: >-
                  --health-cmd pg_isready
                  --health-interval 5s
                  --health-timeout 5s
                  --health-retries 10

            # test/dummy/config/database.yml reads PGHOST/PGPORT/PGUSER/PGPASSWORD.
            env:
              PGHOST: localhost
              PGPORT: 5432
              PGUSER: postgres
              PGPASSWORD: postgres
              RAILS_ENV: test
              CI: true
              JUNIT_REPORT_DIR: ${{ github.workspace }}/tmp/junit

            steps:
              - uses: actions/checkout@v4
              - uses: ruby/setup-ruby@v1
                with:
                  ruby-version: '3.3'
                  bundler-cache: true
              - name: Create the test database
                run: bin/rails db:create
              - name: Run the test suite
                run: bin/rails test
              - name: Keep the JUnit report
                if: always()
                uses: actions/upload-artifact@v4
                with:
                  name: junit
                  path: tmp/junit/
                  if-no-files-found: error

          publish:
            name: Publish + Tag
            needs: test
            if: github.event_name == 'push'
            runs-on: ubuntu-latest
            permissions:
              contents: write # push the version tag and create its release
            steps:
              - uses: actions/checkout@v4
                with:
                  fetch-depth: 0
              - name: Check if version already exists
                run: |
                  version=$(grep -oP 'VERSION = "\\K[^"]+' lib/*/version.rb)
                  echo "version=$version" >> "$GITHUB_ENV"
                  if git rev-parse -q --verify "refs/tags/$version" >/dev/null; then
                    echo "version_exists=true" >> "$GITHUB_ENV"
                  else
                    echo "version_exists=false" >> "$GITHUB_ENV"
                  fi
              - uses: ruby/setup-ruby@v1
                if: env.version_exists == 'false'
                with:
                  ruby-version: '3.3'
              - name: Get the JUnit report
                if: env.version_exists == 'false'
                uses: actions/download-artifact@v4
                with:
                  name: junit
                  path: junit
      YAML

      GEMPUSH_TAG_AND_RELEASE = <<~YAML
        - name: Set git tag
          if: env.version_exists == 'false'
          run: |
            git config --local user.email "noreply@alchemic.it"
            git config --local user.name "AlchemicIT"
            git tag -a "$version" -m "Version $version"
            git push origin "refs/tags/$version"
        - name: Create the release with the JUnit report
          if: env.version_exists == 'false'
          env:
            GH_TOKEN: ${{ github.token }}
          run: |
            gem_name=$(basename *.gemspec .gemspec)
            for f in junit/*.xml; do mv "$f" "junit/$gem_name-$version-$(basename "$f")"; done
            gh release create "$version" --verify-tag --title "$version" \\
              --notes "Test suite green on PostgreSQL 15 (Ruby 3.3). JUnit report attached." junit/*.xml
      YAML

      GEMPUSH_RUBYGEMS_STEP = <<~YAML
              - name: Publish to RubyGems
                if: env.version_exists == 'false'
                env:
                  GEM_HOST_API_KEY: ${{secrets.RUBYGEMS_AUTH_TOKEN}}
                run: |
                  # A rerun after a failed tag push: RubyGems refuses the same version
                  # twice, so a version it already has is not pushed again and the tag and the
                  # release follow.
                  gem_name=$(basename *.gemspec .gemspec)
                  published=$(curl -sS --retry 3 -o /dev/null -w '%{http_code}' \\
                    "https://rubygems.org/api/v2/rubygems/$gem_name/versions/$version.json") || true
                  if [ "$published" = "200" ]; then
                    echo "$gem_name $version is already on RubyGems: not pushing it again"
                    exit 0
                  fi
                  mkdir -p $HOME/.gem
                  touch $HOME/.gem/credentials
                  chmod 0600 $HOME/.gem/credentials
                  printf -- "---\\n:rubygems_api_key: ${GEM_HOST_API_KEY}\\n" > $HOME/.gem/credentials
                  gem build *.gemspec
                  gem push *.gem
      YAML

      # --gem-host other than RubyGems: the gemspec's allowed_push_host names that host, so
      # pushing to RubyGems would be rejected. `gem push --host` reads the key from
      # GEM_HOST_API_KEY, here the GEMS_REPO_CREDENTIALS repository secret (the same name as
      # the GitLab CI variable).
      GEMPUSH_PRIVATE_HOST_STEP = <<~YAML
              # Needs the GEMS_REPO_CREDENTIALS repository secret: the API key of %<url>s.
              - name: Publish to %<host>s
                if: env.version_exists == 'false'
                env:
                  GEM_HOST_API_KEY: ${{secrets.GEMS_REPO_CREDENTIALS}}
                run: |
                  # A rerun after a failed tag push: a version the host already has is not
                  # pushed again, and the tag and the release follow. The host wants the key for
                  # reading too; if the key can't read, the lookup fails and the push runs.
                  gem_name=$(basename *.gemspec .gemspec)
                  if gem spec --remote "$gem_name" -v "$version" --clear-sources \\
                      --source "https://${GEM_HOST_API_KEY}@%<host>s/" >/dev/null 2>&1; then
                    echo "$gem_name $version is already on %<host>s: not pushing it again"
                    exit 0
                  fi
                  gem build *.gemspec
                  gem push --host %<url>s *.gem
      YAML

      GITLAB_CI_HEADER = <<~YAML
        # Test: test_gem runs the suite on PostgreSQL 15 on every branch push, with a JUnit report.
        # Publish: build_gem builds and pushes the gem only when lib/*/version.rb changes and only
        # after a green test_gem (see CLAUDE.md). Security: SAST and Secret Detection report only; security-summary lists their
        # findings and turns orange when there are any. CVEs in the dependencies are checked by the
        # host app's bundler-audit, since this gem commits no Gemfile.lock.
      YAML

      # Same file as the base ATOMs' test/support/junit_report.rb (private ticket 6088 in myapp-acme).
      JUNIT_REPORT_CONTENT = <<~RUBY
        # JUnit XML report for CI, kept with every published version as its test evidence.
        # Off unless JUNIT_REPORT_DIR is set, so a local run keeps the normal Rails output.
        if ENV["JUNIT_REPORT_DIR"].present?
          require "minitest/reporters"
          Minitest::Reporters.use!([
            Minitest::Reporters::DefaultReporter.new,
            Minitest::Reporters::JUnitReporter.new(ENV["JUNIT_REPORT_DIR"], true, single_file: true)
          ])
        end
      RUBY
      MINITEST_REPORTERS_VERSION = "~> 1.8"

      DUMMY_ABILITY_CONTENT = <<~RUBY
        # The host app's Ability, which the Thecore engines reference. Permissions come from
        # thecore_auth_commons' Role/Permission system, so this stays empty, as in a host app.
        class Ability
          include CanCan::Ability

          def initialize(user); end
        end
      RUBY

      DUMMY_DEVISE_CONTENT = <<~RUBY
        Devise.setup do |config|
          config.mailer_sender = "please-change-me@example.com"
          require "devise/orm/active_record"
          config.stretches = Rails.env.test? ? 1 : 12
        end
      RUBY

      # Rails 8 stopped generating app/channels/application_cable (7.2 still did), but
      # thecore_backend_commons includes its cable authentication into
      # ApplicationCable::Connection at boot and its channels subclass ApplicationCable::Channel:
      # without these the dummy app raises NameError before any test runs.
      DUMMY_CABLE_CONNECTION_CONTENT = <<~RUBY
        module ApplicationCable
          class Connection < ActionCable::Connection::Base
          end
        end
      RUBY

      DUMMY_CABLE_CHANNEL_CONTENT = <<~RUBY
        module ApplicationCable
          class Channel < ActionCable::Channel::Base
          end
        end
      RUBY

      SCAFFOLD_DIRECTORIES = %w[
        db/migrate
        app/models/concerns/api
        app/models/concerns/rails_admin
        config/initializers
        config/locales
        lib/root_actions
        lib/member_actions
        lib/collection_actions
        app/assets/javascripts
        app/assets/stylesheets
        app/views/rails_admin/main
        .github/workflows
      ].freeze

      # Gem-name convention (matches real examples in this very ecosystem, including
      # the hyphenated `thecore-example-overrides`) - lowercase, starting with a letter,
      # letters/digits/underscore/hyphen only. Deliberately stricter than NamedBase's
      # own permissive `name` parsing: without this, a name containing a space or
      # shell metacharacter would flow straight into the unescaped shell-out in
      # #create_rails_engine (word-splitting or, worse, executing arbitrary shell),
      # and a namespaced name (`acme/widget`) would desync #atom_root (which uses
      # only #file_name, "widget") from #class_name (which uses the full namespaced
      # "Acme::Widget"), breaking the abilities.rb template.
      NAME_PATTERN = /\A[a-z][a-z0-9_-]*\z/

      def validate_atom_name!
        return if file_name.match?(NAME_PATTERN)

        raise Thor::Error,
          "'#{file_name}' is not a valid ATOM name - use lowercase letters, digits, " \
          "underscores, or hyphens, starting with a letter (e.g. tcp_debugger)."
      end

      def ensure_submodules_dir_exists!
        return if File.directory?(File.join(destination_root, "vendor", "submodules"))

        raise Thor::Error,
          "vendor/submodules does not exist under #{destination_root} - run `rails generate " \
          "thecore:atom` from a Thecore host app root that already has it (see the App " \
          "application template, thecore_generators#17/#18) before creating an ATOM."
      end

      # `rails plugin new`'s own `-f` (force) suppresses its normal file-collision
      # prompt, so without this guard a name colliding with an existing ATOM (a real
      # scenario in this very host app: `vendor/submodules/myapp` already exists)
      # would silently overwrite that ATOM's working tree with freshly-generated
      # plugin skeleton files - caught during review, reproduced directly against
      # this app's own real `myapp` submodule.
      def ensure_atom_does_not_already_exist!
        return unless File.exist?(File.join(destination_root, atom_root))

        raise Thor::Error,
          "#{atom_root} already exists - choose a different name, or remove it first if you " \
          "really mean to regenerate it."
      end

      def validate_gem_host!
        return if gem_host.match?(GEM_HOST_PATTERN)

        raise Thor::Error,
          "--gem-host=#{options[:gem_host]} is not a gem server host name - pass only the host " \
          "(e.g. gems.example.com), or leave it out to publish on rubygems.org."
      end

      def validate_non_interactive_options!
        return unless effectively_non_interactive?

        missing = REQUIRED_STRING_FIELDS.reject { |key, valid| valid.call(options[key]) }.keys
        return if missing.empty?

        raise Thor::Error,
          "Missing required flags for --non-interactive: #{missing.map { |k| "--#{k}" }.join(", ")}"
      end

      def collect_metadata
        @summary = required_field("summary", "the summary of the ATOM, i.e. TCP Debugger")
        @description = required_field("description", "the description of the ATOM, i.e. TCP Debugger")
        @author = required_field("author", "the author of the ATOM, i.e. Alchemic IT")
        @email = required_field("email", "the email of the ATOM author")
        @url = required_field("url", "the url of the ATOM")
      end

      def collect_api_admin_deps_choice
        @include_api_admin_deps =
          if effectively_non_interactive?
            !options[:skip_api_admin_deps]
          else
            ask(
              "Include model_driven_api/thecore_ui_rails_admin as dependencies?",
              default: "yes", limited_to: %w[yes no]
            ) == "yes"
          end
      end

      # Faithful to createATOM.js's own `rails plugin new "<path>" -fG
      # --skip-gemfile-entry --skip-hotwire --full` invocation, cwd'd to
      # vendor/submodules (via #inside, which - unlike file-writing actions below -
      # genuinely changes the OS process's cwd for #run's sake). `bundle exec` is a
      # deliberate addition over the JS original (which shells a bare `rails`,
      # relying entirely on whatever's globally on PATH): it makes gem resolution
      # explicit rather than incidental, and costs nothing in the real host-app case,
      # where cwd already sits under that app's own Gemfile either way. `file_name`
      # is Shellwords-escaped even though #validate_atom_name! already restricts it
      # to a shell-safe character set - defense in depth, matching the same care
      # #git_init_and_commit already takes with the free-text @author/@email.
      #
      # Two flags go beyond createATOM.js (thecore_devcontainer#15): `--database=postgresql`,
      # because PostgreSQL is the only database Thecore targets and an ATOM's
      # Postgres-specific code must be tested on it (the default dummy app is SQLite); and
      # `--skip-ci`, because Thecore writes its own CI (#create_ci_files) and a second,
      # SQLite-based GitHub workflow plus dependabot.yml would be a pipeline nobody maintains.
      def create_rails_engine
        inside("vendor/submodules") do
          run("bundle exec rails plugin new #{Shellwords.escape(file_name)} " \
                "-fG --skip-gemfile-entry --skip-hotwire --full --database=postgresql --skip-ci",
            abort_on_failure: true)
        end
      end

      # The dummy app's database.yml, the pilot ATOM's (myapp) shape: the server comes from
      # the PG* variables (defaulting to the devcontainer's `db` service), the database names
      # are the ATOM's own. Rails' postgresql template names them `dummy_*` and sets no host.
      def configure_dummy_database
        create_file File.join(atom_root, "test/dummy/config/database.yml"), dummy_database_yml, force: true
      end

      # The test-database rule. The devcontainer exports a global DATABASE_URL pointing at the
      # host app's development database, and DATABASE_URL wins over database.yml: without
      # this, the dummy app's schema load (force: :cascade) or db:test:prepare (drop + create)
      # would wipe the host app's development data. It lives in the dummy's boot.rb, not in
      # test/test_helper.rb, so every entry point is covered (the test helper, which sets
      # RAILS_ENV=test before booting, bin/rails db:*, the db:test:prepare subprocess Rails
      # spawns for a pending schema) - same place as in the pilot's own ATOMs. Same URI rule as
      # the App template's test helper: a regex on the path would take a server-only URL's host
      # for the database name.
      def force_atom_database_under_database_url
        append_to_file File.join(atom_root, "test/dummy/config/boot.rb"), <<~RUBY

          # PostgreSQL is the only database target. DATABASE_URL overrides database.yml, and the
          # devcontainer points it at the host app's development database, which this dummy app's
          # schema load or db:test:prepare would clobber. Keep DATABASE_URL's server/credentials,
          # but always use this ATOM's own per-environment database (#{file_name}_test for tests),
          # replacing the one the URL names or adding it when the URL names only the server.
          if ENV["DATABASE_URL"].to_s.start_with?("postgres")
            require "uri"
            atom_database_url = URI.parse(ENV["DATABASE_URL"])
            atom_database_url.path = "/#{file_name}_\#{ENV.fetch("RAILS_ENV", "development")}"
            ENV["DATABASE_URL"] = atom_database_url.to_s
          end
        RUBY
      end

      # The host-app pieces the Thecore engines expect, which a `rails plugin new` dummy lacks:
      # an `Ability` class (the App template writes the pilot's empty one), Devise's ORM hook
      # (`devise:install`), without which thecore_auth_commons' `User` hits `undefined method
      # devise` at boot, and ApplicationCable's base classes, which Rails 8 no longer generates
      # (`skip: true` keeps the ones a Rails 7.2 dummy already has). Same files as the pilot ATOM's (myapp) dummy. Only with the API/Admin
      # dependencies: without them neither CanCan nor Devise is in the bundle.
      def configure_dummy_host_app
        return unless @include_api_admin_deps

        create_file File.join(atom_root, "test/dummy/app/models/ability.rb"), DUMMY_ABILITY_CONTENT
        create_file File.join(atom_root, "test/dummy/config/initializers/devise.rb"), DUMMY_DEVISE_CONTENT
        create_file File.join(atom_root, "test/dummy/app/channels/application_cable/connection.rb"),
          DUMMY_CABLE_CONNECTION_CONTENT, skip: true
        create_file File.join(atom_root, "test/dummy/app/channels/application_cable/channel.rb"),
          DUMMY_CABLE_CHANNEL_CONTENT, skip: true
      end

      # #create_file already `mkdir_p`s its own parent directory, so a separate
      # #empty_directory call per entry would just be redundant work (and, for the
      # 3 of these 12 that #create_scaffold_files/#create_locale_files/
      # #create_ci_files populate with a real file moments later, entirely so).
      def create_scaffold_directories
        SCAFFOLD_DIRECTORIES.each { |dir| create_file(File.join(atom_root, dir, ".keep")) }
      end

      def create_scaffold_files
        create_file File.join(atom_root, "config/initializers/after_initialize.rb"), AFTER_INITIALIZE_CONTENT
        create_file File.join(atom_root, "config/initializers/add_to_db_migration.rb"),
          "Rails.application.config.paths['db/migrate'] << File.expand_path(\"../../db/migrate\", __dir__)\n"
        create_file File.join(atom_root, "config/initializers/assets.rb"), ASSETS_CONTENT
        # CanCan comes with the API/Admin dependencies (model_driven_api -> thecore_auth_commons ->
        # cancancan): without them `include CanCan::Ability` raises NameError at boot, and an ATOM
        # outside the auth stack has no abilities to declare.
        template "abilities.rb.tt", File.join(atom_root, "config/initializers/abilities.rb") if @include_api_admin_deps
        template "seeds.rb.tt", File.join(atom_root, "db/seeds.rb")
      end

      # Bare "en:\n"/"it:\n", matching the exact convention
      # Thecore::Generators::CompanionFiles#write_action_locale_entries! already uses
      # for this identical "no locale file yet" bootstrap case elsewhere in this gem
      # - not the YAML-document-with-null-value shape `{"en"=>nil}.to_yaml` produces,
      # which is equivalent once parsed but an unnecessary second on-disk convention
      # for the same thing.
      def create_locale_files
        create_file File.join(atom_root, "config/locales/en.yml"), "en:\n"
        create_file File.join(atom_root, "config/locales/it.yml"), "it:\n"
      end

      # The real ATOMs' publish CI. GitHub (base gems): gempush.yml publishes from release/3 only,
      # to RubyGems, or with --gem-host to that host (#gempush_yml). GitLab (spot gems, myapp's .gitlab-ci.yml): build_gem runs
      # gem-compile.sh only when lib/*/version.rb changes, never on a tag. gem-compile.sh pushes
      # to GITLAB_GEM_REPO_TARGET, or to RubyGems when it's unset, so the variable is written only
      # for a private gem host: an "https://${GEM_HOST}/" with an empty variable would be
      # "https:///", which is set. SAST and Secret Detection report only; on GitLab CE they stay
      # green whatever they find, so security-summary runs script/security_summary.rb (fetched
      # from thecore's samples by #fetch_security_summary) on their reports.
      def create_ci_files
        create_file File.join(atom_root, ".github/workflows/gempush.yml"), gempush_yml
        create_file File.join(atom_root, ".gitlab-ci.yml"), GITLAB_CI_HEADER + gitlab_ci.to_yaml.delete_prefix("---\n")
      end

      # The JUnit report both CIs keep, loaded by the test helper right after the dummy app boots.
      def create_junit_report
        create_file File.join(atom_root, "test/support/junit_report.rb"), JUNIT_REPORT_CONTENT
        inject_into_file File.join(atom_root, "test/test_helper.rb"),
          "require_relative \"support/junit_report\"\n",
          after: %r{^require "rails/test_help"\n}
      end

      def fetch_security_summary
        %w[script/security_summary.rb test/script/security_summary_test.rb].each do |file|
          Thecore::Generators::SampleFetcher.fetch_thecore_sample(
            self, file, File.join(atom_root, file), label: "the thecore:atom generator"
          )
        end
      end

      def setup_gemfile
        # `rails plugin new --database=postgresql` already declares pg; add it only if a
        # future Rails template stops doing so (Bundler rejects a gem declared twice).
        gemfile_path = File.join(atom_root, "Gemfile")
        has_pg = File.read(File.join(destination_root, gemfile_path)).match?(/^\s*gem\s+["']pg["']/)
        gemfile_addition = +"\n"
        gemfile_addition << "gem 'pg'\n" unless has_pg
        # Same pin as this gem's own Gemfile: Rails 7.2's test runner breaks on Minitest 6
        # ("wrong number of arguments"). Recent 7.2 releases cap it themselves, but nothing else
        # in the ATOM's lockfile-less bundle does (the --skip-api-admin-deps variant even floats
        # to the newest Rails, where 5.x works too: checked on Rails 8.1).
        gemfile_addition << "gem 'minitest', '#{MINITEST_VERSION}'\n"
        # The CI's JUnit report (test/support/junit_report.rb).
        gemfile_addition << "gem 'minitest-reporters', '#{MINITEST_REPORTERS_VERSION}'\n"
        gemfile_addition << "gem 'model_driven_api', #{MODEL_DRIVEN_API_REQUIREMENTS.map { |r| "'#{r}'" }.join(", ")}\n" \
          "gem 'thecore_ui_rails_admin', '#{THECORE_UI_RAILS_ADMIN_VERSION}'\n" if @include_api_admin_deps
        append_to_file gemfile_path, gemfile_addition

        return unless @include_api_admin_deps

        append_to_file File.join(atom_root, "lib", "#{file_name}.rb"),
          "\nrequire 'model_driven_api'\nrequire 'thecore_ui_rails_admin'\n"
      end

      # One read, one write, one pass of in-memory substitutions - not createATOM.js's
      # own blind "rewrite every line, branching on substring" approach (the current
      # `rails plugin new --full` gemspec template, verified directly against a real
      # generation rather than assumed from the JS original, has moved on
      # significantly: new `homepage_uri`/`license` lines, different summary/
      # description wording - a full-file line-by-line port would silently stop
      # matching several of these fields), and not 8 separate #gsub_file calls
      # either (each its own full read-modify-write cycle against the same small
      # file - wasted I/O for no benefit). One deliberate correctness fix over the
      # original along the way: the JS's `.add_dependency` branch *replaces* the
      # whole line, which happens to be `spec.add_dependency "rails", ...` in
      # current Rails - silently dropping the gem's own Rails dependency entirely.
      # This appends the two Thecore dependencies right after that line instead of
      # replacing it.
      def setup_gemspec
        gemspec_path = File.join(atom_root, "#{file_name}.gemspec")
        content = File.read(File.join(destination_root, gemspec_path))

        content = content.sub(/^(\s*spec\.add_dependency\s+["']rails["'].*)$/) do
          next Regexp.last_match(1) unless @include_api_admin_deps

          "#{Regexp.last_match(1)}\n  spec.add_dependency \"model_driven_api\", #{MODEL_DRIVEN_API_REQUIREMENTS.map(&:inspect).join(", ")}\n" \
            "  spec.add_dependency \"thecore_ui_rails_admin\", \"#{THECORE_UI_RAILS_ADMIN_VERSION}\""
        end
        content = content.sub(/^\s*spec\.authors\s*=.*$/, "  spec.authors     = [#{@author.to_s.inspect}]")
        content = content.sub(/^\s*spec\.email\s*=.*$/, "  spec.email       = [#{@email.to_s.inspect}]")
        content = content.sub(/^\s*spec\.homepage\s*=.*$/, "  spec.homepage    = #{@url.to_s.inspect}")
        content = content.sub(/^\s*spec\.summary\s*=.*$/, "  spec.summary     = #{@summary.to_s.inspect}")
        content = content.sub(/^\s*spec\.description\s*=.*$/, "  spec.description = #{@description.to_s.inspect}")
        content = content.sub(/^(\s*spec\.add_dependency\s+["']rails["']).*$/) { "#{Regexp.last_match(1)}, #{RAILS_REQUIREMENTS.map(&:inspect).join(", ")}" }
        content = content.sub(/^\s*spec\.metadata\["allowed_push_host"\]\s*=.*$/,
          "  spec.metadata[\"allowed_push_host\"] = \"https://#{gem_host}\"")
        content = content.sub(/^\s*spec\.metadata\["source_code_uri"\]\s*=.*$/,
          '  spec.metadata["source_code_uri"] = spec.homepage')
        content = content.sub(/^\s*spec\.metadata\["changelog_uri"\]\s*=.*$/,
          '  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/release/3/CHANGELOG.md"')

        create_file gemspec_path, content, force: true
      end

      # Completes this generator's scope (thecore_generators#22, ADR 0006): fetches
      # thecore's own samples/ATOM_CLAUDE.md and writes it as the new ATOM's
      # CLAUDE.md, via the shared Thecore::Generators::SampleFetcher - the same
      # THECORE_SAMPLES_SOURCE mechanism the App template's own (separate, still
      # independent - see sample_fetcher.rb's own header for why) asset fetch
      # already established.
      #
      # A fetch failure here raises SystemExit (via Kernel#abort), not Thor::Error
      # like every guard method above - a deliberate inconsistency, not an
      # oversight: it matches the App template's own established convention for
      # this exact class of failure (an external, this-run-only fetch, as opposed
      # to a validation the generator could have caught before doing any real
      # work), and the ticket's own acceptance criteria asks for "fail-fast abort,"
      # not a Thor::Error. A failure here does leave the partially-generated
      # vendor/submodules/<name> directory behind (rails plugin new/the Gemfile/
      # gemspec edits already succeeded) - #ensure_atom_does_not_already_exist!
      # then refuses a same-named retry until it's removed by hand; the abort
      # message says so.
      def fetch_claude_md
        Thecore::Generators::SampleFetcher.fetch_thecore_sample(
          self, "ATOM_CLAUDE.md", File.join(atom_root, "CLAUDE.md"), label: "the thecore:atom generator"
        )
      end

      # `-fG` (`rails plugin new`'s own force+skip-git flags) means no git repo and no
      # .gitignore exist yet at this point - a deliberate gap in createATOM.js this
      # ticket narrows, not fully closes (ADR 0006): a local, safe `git init` +
      # initial commit, but remote creation and `git submodule add` stay a logged,
      # human-run follow-up rather than something this generator automates. No
      # .gitignore is written (out of this ticket's scope - see ADR 0006/the ticket's
      # own acceptance criteria, which doesn't list one): verified directly that a
      # fresh `rails plugin new --full` output has no log/tmp/sqlite artifacts yet to
      # need ignoring - nothing has been bundled or run against the dummy app at this
      # point, so the initial commit is clean regardless.
      def git_init_and_commit
        atom_path = File.join(destination_root, atom_root)
        committed = inside(atom_root) do
          run("git init -q -b release/3", abort_on_failure: true)
          run("git add -A", abort_on_failure: true)
          # Not abort_on_failure: a freshly-generated tree always has something to
          # commit in normal use, but `git commit` failing (e.g. "nothing to
          # commit", however that state arose) shouldn't kill the whole process via
          # a raw, unexplained Kernel#abort when every file this generator actually
          # promises has already been written successfully by this point. The
          # result is still checked below, so a real failure changes what gets
          # logged rather than being silently treated as success.
          run(
            "git -c user.name=#{Shellwords.escape(@author)} -c user.email=#{Shellwords.escape(@email)} " \
              'commit -q -m "Initial commit"',
            abort_on_failure: false
          )
        end

        if committed
          say_status :next_steps, <<~MSG.strip, :yellow
            #{file_name} is git-initialized locally with one commit, but has no remote yet. To finish wiring it in:
              1. Create a repository for it on the git host of your choice (GitHub, GitLab, ...)
              2. cd #{atom_path} && git remote add origin <remote-url> && git push -u origin release/3
              3. From this app's root: git submodule add -b release/3 <remote-url> vendor/submodules/#{file_name}
            Until the gem is published, this app's Gemfile uses it from the submodule:
              gem "#{file_name}", path: "vendor/submodules/#{file_name}"
            Once published (bump lib/#{file_name}/version.rb and push to release/3; the CI publishes it), switch to the published gem:
              4. Replace that line with gem "#{file_name}", "~> <major.minor>"#{published_gem_location}
              5. bundle update #{file_name} --conservative, then commit Gemfile.lock together with the submodule pointer
            Its own tests run from its directory, on its own test database: cd #{atom_path} && bundle install && bin/rails db:create && bin/rails test
            From then on every change follows the same loop: edit and test in vendor/submodules/#{file_name}, bump the version, push to release/3, wait for the gem server, bundle update #{file_name} --conservative, commit Gemfile.lock + the submodule pointer.
          MSG
        else
          say_status :warning, <<~MSG.strip, :red
            #{file_name} was git-initialized, but `git commit` did not succeed - it has no commit
            yet. Check the output above, commit by hand once resolved, then follow the usual
            steps to create a remote and `git submodule add` it into this app.
          MSG
        end
      end

      # Guards against the same name-collision scenario #ensure_atom_does_not_already_exist!
      # protects the ATOM directory itself from: a host Gemfile that already
      # declares a same-named gem (real in this very host app - `myapp` is
      # resolved from a gem server today) would otherwise get a second, conflicting
      # `gem "myapp", path: ...` line appended, and the next `bundle install`
      # fails outright ("You cannot specify the same gem twice"). In the normal
      # case (no prior entry) this is unreachable in practice anyway, since
      # #ensure_atom_does_not_already_exist! already refuses a name whose
      # vendor/submodules/<name> directory exists - kept as its own explicit check
      # since a Gemfile entry and a vendor/submodules directory are two independent
      # pieces of state that could in principle drift apart.
      def add_gem_to_host_gemfile
        gemfile_path = File.join(destination_root, "Gemfile")
        if File.exist?(gemfile_path) && File.read(gemfile_path).match?(/^\s*gem\s+["']#{Regexp.escape(file_name)}["']/)
          say_status :skip, "Gemfile already declares '#{file_name}' - not adding a second entry", :yellow
          return
        end

        gem file_name, path: "vendor/submodules/#{file_name}"
      end

      private

      def gitlab_ci
        variables = { "GITLAB_EMAIL" => @email, "GITLAB_USER_NAME" => @author }
        variables["GITLAB_GEM_REPO_TARGET"] = "https://#{gem_host}/" unless rubygems_host?
        variables["GEM_HOST_API_KEY"] = "${GEMS_REPO_CREDENTIALS}"
        {
          "image" => "gabrieletassoni/vscode-devcontainers-thecore:3",
          "variables" => variables,
          "stages" => %w[test build],
          # thecore_generators#26 (myapp's own CI): the dummy app on PostgreSQL 15 (never
          # SQLite) on every branch push; build_gem needs it, so a red test never publishes.
          "test_gem" => {
            "stage" => "test",
            "rules" => [
              { "if" => "$CI_COMMIT_TAG", "when" => "never" },
              { "if" => "$CI_COMMIT_BRANCH" },
            ],
            "services" => [{ "name" => "postgres:15-bookworm", "alias" => "db" }],
            "variables" => {
              "POSTGRES_PASSWORD" => "postgres", # Throwaway service container, gone with the job.
              "PGHOST" => "db",
              "PGUSER" => "postgres",
              "PGPASSWORD" => "postgres",
              "RAILS_ENV" => "test",
              "CI" => "true",
              "JUNIT_REPORT_DIR" => "$CI_PROJECT_DIR/tmp/junit",
            },
            "script" => ["bundle install --quiet", "bin/rails db:create", "bin/rails test"],
            "artifacts" => {
              "when" => "always",
              "expire_in" => "30 days",
              "paths" => ["tmp/junit/"],
              "reports" => { "junit" => "tmp/junit/*.xml" },
            },
          },
          "build_gem" => {
            "rules" => [
              { "if" => "$CI_COMMIT_TAG", "when" => "never" },
              { "changes" => ["lib/*/version.rb"], "when" => "on_success" },
              { "when" => "never" },
            ],
            "stage" => "build",
            "needs" => ["test_gem"], # also downloads test_gem's tmp/junit/
            "script" => ["/usr/bin/gem-compile.sh"],
            # The published version's test evidence: the JUnit report of the green run that
            # gated it, kept in the pipeline of the commit that changed version.rb.
            "artifacts" => {
              "name" => "junit-$CI_PROJECT_NAME-$CI_COMMIT_SHORT_SHA",
              "expire_in" => "never",
              "paths" => ["tmp/junit/"],
            },
          },
          "include" => [
            { "template" => "Jobs/SAST.gitlab-ci.yml" },
            { "template" => "Jobs/Secret-Detection.gitlab-ci.yml" },
          ],
          "semgrep-sast" => {
            "needs" => [],
            "variables" => { "SAST_EXCLUDED_PATHS" => "spec, test, tests, tmp, vendor, node_modules" },
          },
          "secret_detection" => { "needs" => [] },
          "security-summary" => {
            "stage" => "test",
            "needs" => [
              { "job" => "semgrep-sast", "optional" => true },
              { "job" => "secret_detection", "optional" => true },
            ],
            "allow_failure" => true,
            "rules" => [{ "if" => '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_BRANCH' }],
            "script" => ["ruby script/security_summary.rb gl-sast-report.json gl-secret-detection-report.json"],
          },
        }
      end

      # --gem-host, tolerating a scheme and a trailing slash (a URL copied from a browser).
      def gem_host
        options[:gem_host].to_s.strip.sub(%r{\Ahttps?://}i, "").chomp("/").downcase
      end

      def published_gem_location
        return "" if rubygems_host?

        %( inside the `source "https://#{gem_host}/" do ... end` block)
      end

      # The GitHub publish workflow pushes to the same host the gemspec's allowed_push_host names.
      def gempush_yml
        step = rubygems_host? ? GEMPUSH_RUBYGEMS_STEP : format(GEMPUSH_PRIVATE_HOST_STEP, host: gem_host, url: "https://#{gem_host}")
        # The step is a heredoc of its own: indent it to the steps list's level.
        GEMPUSH_TEST_AND_CHECK + (step + GEMPUSH_TAG_AND_RELEASE).gsub(/^/, "      ")
      end

      def rubygems_host?
        gem_host == "rubygems.org"
      end

      def atom_root
        File.join("vendor", "submodules", file_name)
      end

      def dummy_database_yml
        <<~YAML
          # PostgreSQL only: Thecore targets PostgreSQL exclusively, so this dummy app does too
          # (never SQLite). When DATABASE_URL is set (e.g. in the devcontainer), config/boot.rb
          # keeps only its server/credentials and forces #{file_name}_<RAILS_ENV> as the database.
          default: &default
            adapter: postgresql
            encoding: unicode
            host: <%= ENV.fetch("PGHOST", "db") %>
            port: <%= ENV.fetch("PGPORT", 5432) %>
            username: <%= ENV.fetch("PGUSER", "postgres") %>
            password: <%= ENV.fetch("PGPASSWORD", "postgres") %>
            pool: <%= ENV.fetch("RAILS_MAX_THREADS") { 5 } %>

          development:
            <<: *default
            database: #{file_name}_development

          test:
            <<: *default
            database: #{file_name}_test

          production:
            <<: *default
            database: #{file_name}_production
        YAML
      end

      # True whenever prompting for input isn't viable: --non-interactive was
      # passed explicitly, or (via the shared Thecore::Generators::TtyDetection,
      # also used by AssociationWiring's own `interactive_association_prompt?`)
      # there's no real TTY behind stdin/stdout at all - a CI runner or a
      # shelled-out child process that simply forgot the flag. Without this,
      # #required_field's own `ask`-in-a-loop would spin forever re-prompting a
      # stream that can never supply input, since a closed/EOF stdin makes Thor's
      # `ask` return nil immediately.
      def effectively_non_interactive?
        options[:non_interactive] || !Thecore::Generators::TtyDetection.real_tty?
      end

      # Interactive: loop with Thor's own `ask` until the validator passes, echoing
      # the same "not valid, try again" wording createATOM.js's input boxes used.
      # Non-interactive (explicit or TTY-detected): already validated present by
      # #validate_non_interactive_options! (a task method that always runs first),
      # so this simply reads the option.
      def required_field(key, prompt_hint)
        return options[key] if effectively_non_interactive?

        validate = REQUIRED_STRING_FIELDS.fetch(key)
        loop do
          value = ask("Enter #{prompt_hint}:")
          return value if validate.call(value)

          say_status :error, "The #{key} is not valid. Please try again.", :red
        end
      end

    end
  end
end
