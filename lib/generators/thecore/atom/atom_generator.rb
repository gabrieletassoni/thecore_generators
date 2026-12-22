require "rails/generators/named_base"
require "generators/thecore/exit_on_failure"
require "generators/thecore/tty_detection"
require "generators/thecore/sample_fetcher"
require "shellwords"
require "yaml"
require "set"
require "bundler"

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
      extend Thecore::Generators::ExitOnFailure

      desc "Creates a Thecore ATOM in vendor/submodules/NAME: an engine on the ATOM CI line, its Dummy app on " \
        "PostgreSQL, CLAUDE.md, a local git repository on release/3 and a path entry in this app's Gemfile. NAME " \
        "is underscored, as Rails does: my-atom becomes vendor/submodules/my_atom and the gem my_atom."

      class_option :non_interactive, type: :boolean, default: false,
        desc: "Skip all interactive prompts; every required value must be supplied " \
              "via --summary/--description/--author/--email/--url, and the Thecore " \
              "dependencies come only from --with (none when it is left out)"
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
      class_option :with, type: :string, default: nil,
        desc: "Thecore ATOMs this ATOM depends on, comma separated (e.g. " \
              "--with=thecore_backend_commons,thecore_settings). Each one must be resolved by this " \
              "host app's Gemfile.lock and is declared in the gemspec at ~> X.Y of that version " \
              "(thecore ADR 0012). Interactively it is a prompt; empty means none"

      class_option :gem_host, type: :string, default: "rubygems.org",
        desc: "Where the ATOM's gem is published: rubygems.org (the default, as for the base " \
              "thecore_* gems, MIT) or a private gem server's host name (e.g. gems.example.com, " \
              "LicenseRef-Bancolini-Proprietary). Sets the gemspec's allowed_push_host and the " \
              "publish target of both CI callers to match"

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

      # The Dummy app's dev/test gems (thecore ADR 0012), the same pins as the ATOMs on the line:
      # Rails' test runner breaks on Minitest 6, minitest-reporters writes the CI's JUnit report.
      DEV_TEST_GEMS = [%(gem "pg"), %(gem "minitest", "~> 5.25"), %(gem "minitest-reporters", "~> 1.8")].freeze
      # The Rails line of the ATOM CI line atom-ci/v3 (thecore ADR 0012), the only one an ATOM is
      # tested on. The upper bound stays because ATOMs commit no Gemfile.lock.
      RAILS_REQUIREMENTS = [">= 8.1", "< 8.2"].freeze
      # The ATOM CI line every generated ATOM calls (thecore ADR 0011): only its thin callers and
      # lint files are written here, never copies of its jobs.
      ATOM_CI_LINE = "atom-ci/v3"
      ATOM_CI_RAW = "https://raw.githubusercontent.com/gabrieletassoni/thecore/#{ATOM_CI_LINE}".freeze
      DEPENDENCIES_PROMPT = "Thecore ATOMs this ATOM depends on (comma separated, empty for none):"
      # Licence policy (thecore ADR 0015): base gems on RubyGems are MIT, gems on a private
      # (Bancolini) gem server are first-party and proprietary.
      PROPRIETARY_LICENCE = "LicenseRef-Bancolini-Proprietary"
      GEM_HOST_PATTERN = /\A[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:\d+)?\z/i

      # Faithful port of templates/createATOM/after_initialize.rb /
      # templates/createATOM/assets.rb in thecore_code_extension — static content,
      # no per-ATOM interpolation, so these are plain constants rather than .tt files.
      AFTER_INITIALIZE_CONTENT = <<~RUBY
        Rails.application.configure do
          config.after_initialize do
            # For example, it can be used to load a root action defined in lib, for example:
            # require "root_actions/tcp_debug"
          end
        end
      RUBY

      ASSETS_CONTENT = <<~RUBY
        # PLEASE, uncomment if needed.
        # For example, for a root action called tcp_debug, these lines precompile its CSS and JavaScript:
        # Rails.application.config.assets.precompile += %w[
        #   main_tcp_debug.js
        #   main_tcp_debug.css
        # ]
      RUBY

      # The MIT licence text of Rails' plugin template (railties' MIT-LICENSE.tt), below its
      # copyright line.
      MIT_LICENCE_BODY = <<~TEXT.freeze
        Permission is hereby granted, free of charge, to any person obtaining
        a copy of this software and associated documentation files (the
        "Software"), to deal in the Software without restriction, including
        without limitation the rights to use, copy, modify, merge, publish,
        distribute, sublicense, and/or sell copies of the Software, and to
        permit persons to whom the Software is furnished to do so, subject to
        the following conditions:

        The above copyright notice and this permission notice shall be
        included in all copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
        EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
        MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
        NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
        LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
        OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
        WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
      TEXT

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

      # The ATOM CI line's test job runs `rake test` from the ATOM's root; Rails' plugin Rakefile
      # only exposes the Dummy app's own `app:test`.
      RAKEFILE_CONTENT = <<~RUBY
        require "bundler/setup"

        APP_RAKEFILE = File.expand_path("test/dummy/Rakefile", __dir__)
        load "rails/tasks/engine.rake"

        require "bundler/gem_tasks"
        require "rake/testtask"

        # The ATOM CI line (thecore atom-ci/v3) runs the suite with `rake test` from this directory.
        Rake::TestTask.new(:test) do |t|
          t.libs << "test"
          t.pattern = "test/**/*_test.rb"
          t.verbose = false
        end

        task default: :test
      RUBY

      # Gemfile.lock stays untracked (the nightly resolves fresh dependencies); the rest is what
      # rubocop, the Dummy app and the ATOM CI line's scripts write when run locally.
      GITIGNORE_CONTENT = <<~GITIGNORE
        # ATOMs commit no Gemfile.lock: the ATOM CI line's nightly resolves fresh dependencies.
        Gemfile.lock
        # rubocop: downloaded cache of the ATOM CI line base
        .rubocop-https*
        # ATOM CI line, when its scripts run locally: line checkout, SimpleCov Gemfile, reports
        /.atom-ci/
        Gemfile.atom-ci*
        /sbom/
        /licences/
        /coverage/
        # Build and Dummy app runtime files
        /.bundle/
        /pkg/
        *.gem
        /tmp/
        /log/*.log
        /test/dummy/db/*.sqlite3
        /test/dummy/log/*.log
        /test/dummy/storage/
        /test/dummy/tmp/
        # Secrets never go in an ATOM (thecore_generators#43)
        /.env*
        /test/dummy/config/*.key
      GITIGNORE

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

      # Host contract (thecore ADR 0014 kind C): thecore_backend_commons and mission_control-jobs
      # (through thecore_background_jobs) configure the host app's asset pipeline at boot
      # (`config.assets.prefix`, `.paths`, `.precompile`), which a host app gets from Propshaft.
      # The Dummy app serves no assets and its Gemfile holds no asset gem (ADR 0012), so a plain
      # options object takes those settings; without it boot fails with `undefined method assets`.
      DUMMY_ASSETS_CONTENT = <<-RUBY

    # Host contract (thecore ADR 0014 kind C): the Thecore engines configure the host app's asset
    # pipeline (Propshaft in a host app). The Dummy app serves no assets: a stand-in takes the settings.
    config.assets = ActiveSupport::OrderedOptions.new.merge!(paths: [], precompile: [])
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

      # The Thecore ATOMs this ATOM depends on (thecore ADR 0012): opt-in, from --with (which skips
      # the prompt) or, when interactive, from the prompt (asked again until every name resolves). Each one must be
      # resolved by the host app's Gemfile.lock, whose version gives the gemspec's `~> X.Y`. Runs
      # before `rails plugin new`, so a wrong name creates nothing. Returns { name => requirement }.
      def collect_dependencies
        @dependencies =
          if effectively_non_interactive? || !options[:with].nil?
            resolve_dependencies(options[:with]) { |message| raise Thor::Error, message }
          else
            loop do
              chosen = resolve_dependencies(ask(DEPENDENCIES_PROMPT)) do |message|
                say_status :error, message, :red
                nil
              end
              break chosen if chosen
            end
          end
      end

      # The ATOM's CLAUDE.md, fetched into memory before anything is written (thecore_generators#41,
      # GEN-053): a fetch failure aborts with nothing to clean up. Written by #fetch_claude_md.
      def prefetch_claude_md
        @claude_md = Thecore::Generators::SampleFetcher.read_thecore_sample(
          self, "ATOM_CLAUDE.md", label: "the thecore:atom generator before it wrote anything"
        )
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
      #
      # The path is absolute (thecore_generators#41, GEN-040): in a host app with a standard
      # bin/rails, railties' exe/rails delegates `rails plugin new` to that bin/rails, which runs
      # from the host root, so a relative name created the engine at `<host>/<name>`.
      def create_rails_engine
        atom_path = File.join(destination_root, atom_root) # before #inside moves destination_root
        inside("vendor/submodules") do
          run("bundle exec rails plugin new #{Shellwords.escape(atom_path)} " \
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

      # The host-app pieces the Thecore engines expect, which a `rails plugin new` dummy lacks,
      # written only when the chosen dependencies bring Devise or CanCanCan (thecore ADR 0012): an
      # `Ability` class (the App template writes the pilot's empty one), Devise's ORM hook
      # (`devise:install`), without which thecore_auth_commons' `User` hits `undefined method
      # devise` at boot, ApplicationCable's base classes, which Rails 8 no longer generates
      # while thecore_backend_commons includes its cable authentication into them at boot, and a
      # stand-in for the host's asset pipeline (DUMMY_ASSETS_CONTENT). Same files as the pilot
      # ATOM's (myapp) dummy.
      def configure_dummy_host_app
        return unless needs_dummy_host_pieces?

        create_file File.join(atom_root, "test/dummy/app/models/ability.rb"), DUMMY_ABILITY_CONTENT
        create_file File.join(atom_root, "test/dummy/config/initializers/devise.rb"), DUMMY_DEVISE_CONTENT
        create_file File.join(atom_root, "test/dummy/app/channels/application_cable/connection.rb"),
          DUMMY_CABLE_CONNECTION_CONTENT, skip: true
        create_file File.join(atom_root, "test/dummy/app/channels/application_cable/channel.rb"),
          DUMMY_CABLE_CHANNEL_CONTENT, skip: true
        inject_into_file File.join(atom_root, "test/dummy/config/application.rb"), DUMMY_ASSETS_CONTENT,
          after: /^\s*config\.load_defaults .*\n/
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
          "Rails.application.config.paths[\"db/migrate\"] << File.expand_path(\"../../db/migrate\", __dir__)\n"
        create_file File.join(atom_root, "config/initializers/assets.rb"), ASSETS_CONTENT
        # Only when a chosen dependency brings CanCanCan: without it `include CanCan::Ability`
        # raises NameError at boot, and an ATOM outside the auth stack has no abilities to declare.
        template "abilities.rb.tt", File.join(atom_root, "config/initializers/abilities.rb") if brings?("cancancan")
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

      # What `rails plugin new` writes for a CI and a style the ATOM CI line replaces: Rails'
      # omakase rubocop (its .rubocop.yml and bin/rubocop, whose gem the Gemfile no longer has),
      # the Dummy app's `bin/ci` and config/ci.rb, and its Propshaft settings (Propshaft left the
      # Gemfile with every other gem Rails adds there).
      def remove_rails_ci_and_style
        %w[.rubocop.yml bin/rubocop test/dummy/bin/ci test/dummy/config/ci.rb
           test/dummy/config/initializers/assets.rb].each do |file|
          remove_file File.join(atom_root, file)
        end
        gsub_file File.join(atom_root, "test/dummy/config/environments/development.rb"),
          /\n  # Suppress logger output for asset requests\.\n  config\.assets\.quiet = true\n/, ""
      end

      # Only the thin callers of the ATOM CI line (thecore ADR 0011/0012): lint, Dummy app tests,
      # gem SBOM, security and licence gate at push/PR, release and nightly all live on the line.
      # The only input is the publish target (--gem-host). The GitHub nightly is the caller's
      # schedule; the GitLab one is a pipeline schedule the Nightly watcher creates (ADR 0018).
      def create_ci_files
        create_file File.join(atom_root, ".github/workflows/gempush.yml"), gempush_yml
        create_file File.join(atom_root, ".gitlab-ci.yml"), gitlab_ci_yml
      end

      # The line's rubocop base, inherited by URL; `--ignore-parent-exclusion` keeps the base's
      # Exclude list working inside a host app's vendor/submodules; rubocop's download of the base
      # and the files the line's scripts write locally stay out of git, and so does Gemfile.lock
      # (the nightly resolves fresh dependencies). No brakeman or bundler-audit ignore file: one is
      # added only when a finding is accepted rather than fixed.
      def create_lint_files
        create_file File.join(atom_root, ".rubocop.yml"), <<~YAML
          # Lint base: the ATOM CI line's shared rubocop config (thecore ADR 0011). New code may not add
          # offences; CI lints with the rubocop versions the line pins in ci/versions.yml.
          inherit_from:
            - #{ATOM_CI_RAW}/ci/rubocop.yml

          # The line publishes with an API key (RUBYGEMS_AUTH_TOKEN or the gem server's key), which a gem
          # requiring MFA would refuse without a one-time password.
          Gemspec/RequireMFA:
            Enabled: false
        YAML
        create_file File.join(atom_root, ".rubocop"), "--ignore-parent-exclusion\n"
        create_file File.join(atom_root, ".gitignore"), GITIGNORE_CONTENT
      end

      # The empty Behaviour inventory with its header (thecore ADR 0013), which the
      # behaviour-inventory skill (thecore-skills plugin) fills seam by seam.
      def create_behaviour_inventory
        create_file File.join(atom_root, "docs/BEHAVIOUR_INVENTORY.md"), <<~MARKDOWN
          # Behaviour inventory: #{file_name}

          - **ATOM**: #{file_name}, release line 3 (#{atom_version})
          - **Last full audit**: none
          - **Seams**: none yet

          The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
          drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
          only `confirmed` entries drive `/tdd`, and test names start with the entry id. Inventory, tests
          and code change in the same commit.
        MARKDOWN
      end

      # The JUnit report the line keeps, loaded by the test helper right after the dummy app boots.
      def create_junit_report
        create_file File.join(atom_root, "test/support/junit_report.rb"), JUNIT_REPORT_CONTENT
        inject_into_file File.join(atom_root, "test/test_helper.rb"),
          "require_relative \"support/junit_report\"\n",
          after: %r{^require "rails/test_help"\n}
      end

      # The line's test job runs `rake test` from the ATOM's root (atom-ci/v3, ci/bin/test), and a
      # plugin's Rakefile only has the Dummy app's tasks (`app:test`).
      def setup_rakefile
        create_file File.join(atom_root, "Rakefile"), RAKEFILE_CONTENT, force: true
      end

      # The Gemfile holds `gemspec` plus the Dummy app's dev/test gems only (thecore ADR 0012):
      # every runtime dependency lives in the gemspec. The one addition is a `source ... do` block
      # for a dependency published on a private gem server, so that the ATOM's own bundle (which
      # has no other source for it) resolves it.
      def setup_gemfile
        content = +<<~RUBY
          source "https://rubygems.org"

          # Every runtime dependency, Rails included, lives in #{file_name}.gemspec (thecore ADR 0012):
          # the Dummy app (test/dummy) declares only this ATOM, so a missing one fails as a gemspec bug.
          gemspec

          # Dev/test only. The suite runs on PostgreSQL, never SQLite.
          #{DEV_TEST_GEMS[0]}
          # Rails' test runner breaks on minitest 6.
          #{DEV_TEST_GEMS[1]}
          # JUnit XML report in CI (test/support/junit_report.rb, only when JUNIT_REPORT_DIR is set).
          #{DEV_TEST_GEMS[2]}
        RUBY
        private_sources.each do |remote, names|
          content << "\n# Published on #{remote}, not RubyGems: the gemspec's requirement applies.\n"
          content << "source #{remote.inspect} do\n"
          names.each { |name| content << "  gem #{name.inspect}\n" }
          content << "end\n"
        end
        create_file File.join(atom_root, "Gemfile"), content, force: true

        return if @dependencies.empty?

        prepend_to_file File.join(atom_root, "lib", "#{file_name}.rb"),
          @dependencies.keys.map { |name| "require #{name.inspect}\n" }.join
      end

      # One read, one write, one pass of in-memory substitutions over Rails' gemspec template.
      # Dependencies (thecore ADR 0012): Rails on the line's Rails line, plus each --with ATOM at
      # `~> X.Y` of the version the host resolves. Licence (ADR 0015): MIT on RubyGems, with the
      # author in MIT-LICENSE; on a private gem server a first-party proprietary package, without it.
      def setup_gemspec
        gemspec_path = File.join(atom_root, "#{file_name}.gemspec")
        content = File.read(File.join(destination_root, gemspec_path))

        dependencies = [
          "  # The Rails line of the ATOM CI line #{ATOM_CI_LINE} (thecore ADR 0012), the only one this gem is",
          "  # tested on. The upper bound stays because ATOMs commit no Gemfile.lock.",
          "  spec.add_dependency \"rails\", #{RAILS_REQUIREMENTS.map(&:inspect).join(", ")}",
        ]
        dependencies += @dependencies.map { |name, requirement| "  spec.add_dependency #{name.inspect}, #{requirement.inspect}" }
        content = content.sub(/^\s*spec\.add_dependency\s+["']rails["'].*$/) { dependencies.join("\n") }
        # Rails writes no licence line when `rails plugin new` runs inside an application (from a
        # host's bin/rails, thecore_generators#41): it goes after the description either way.
        content = content.sub(/^\s*spec\.license\s*=.*\n/, "")
        # Block forms throughout: the free text is written as given, never as a replacement
        # pattern (`\1` in an author name, thecore_generators#42).
        {
          "authors" => "  spec.authors     = [#{@author.to_s.inspect}]",
          "email" => "  spec.email       = [#{@email.to_s.inspect}]",
          "homepage" => "  spec.homepage    = #{@url.to_s.inspect}",
          "summary" => "  spec.summary     = #{@summary.to_s.inspect}",
          "description" => "  spec.description = #{@description.to_s.inspect}\n  spec.license     = #{licence.inspect}\n  " \
                           "# The Ruby of the ATOM CI line (ci/versions.yml).\n  spec.required_ruby_version = \">= 3.3\"",
        }.each { |field, line| content = content.sub(/^\s*spec\.#{field}\s*=.*$/) { line } }
        content = content.sub(/^\s*spec\.metadata\["allowed_push_host"\]\s*=.*$/) do
          "  spec.metadata[\"allowed_push_host\"] = \"https://#{gem_host}\""
        end
        content = content.sub(/^\s*spec\.metadata\["source_code_uri"\]\s*=.*$/) do
          '  spec.metadata["source_code_uri"] = spec.homepage'
        end
        content = content.sub(/^\s*spec\.metadata\["changelog_uri"\]\s*=.*$/) do
          '  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/release/3/CHANGELOG.md"'
        end
        content = content.sub(/, "MIT-LICENSE"/, "") unless rubygems_host?

        create_file gemspec_path, content, force: true
        write_licence_file
      end

      # What rubocop can't autocorrect in Rails' plugin templates (the line's lint blocks from the
      # first push): a documented top-level module, and an engine route block that isn't empty.
      # The block form of gsub_file writes the free text as given: a replacement string would expand
      # backreferences such as `\0` (thecore_generators#42, GEN-048).
      def prepare_sources_for_lint
        summary = @summary.to_s.gsub(/\s+/, " ")
        gsub_file(File.join(atom_root, "lib", "#{file_name}.rb"), /^module #{class_name}$/) do
          "# #{summary}\nmodule #{class_name}"
        end
        gsub_file File.join(atom_root, "config/routes.rb"), /\.routes\.draw do\nend/,
          ".routes.draw do\n  # This ATOM's routes.\nend"
      end

      # Rails' templates follow its omakase style, not the line's rubocop base: rubocop autocorrects
      # them with the host app's own rubocop and rubocop-rails (MyApp bundles both), so the first
      # push is lint-clean. Without them the ATOM is left as generated, and the next steps say so.
      def autocorrect_lint
        unless rubocop_in_bundle?
          return say_status(:lint, "rubocop and rubocop-rails are not in this app's bundle: run `rubocop -A` in " \
            "#{atom_root} before the first push (the ATOM CI line lints every push)", :yellow)
        end

        clean = inside(atom_root) do
          run("BUNDLE_GEMFILE=#{Shellwords.escape(Bundler.default_gemfile.to_s)} bundle exec rubocop -A --format quiet",
            abort_on_failure: false)
        end
        return if clean

        say_status :lint, "rubocop left offences in #{atom_root}: fix them before the first push " \
          "(the ATOM CI line lints every push)", :yellow
      end

      # Writes the ATOM's CLAUDE.md from thecore's samples/ATOM_CLAUDE.md (thecore_generators#22, ADR
      # 0006), fetched by #prefetch_claude_md before `rails plugin new` (thecore_generators#41).
      def fetch_claude_md
        create_file File.join(atom_root, "CLAUDE.md"), @claude_md, force: true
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
            Its own tests run from its directory, on its own test database, as the ATOM CI line runs them: cd #{atom_path} && bundle install && (cd test/dummy && RAILS_ENV=test bin/rails db:create) && bundle exec rake test
            Its CI is the ATOM CI line #{ATOM_CI_LINE}: ask the maintainer to add it to the Nightly watcher's watched list (thecore docs/GUIDE.md section 4.2.3).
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

      # Parses a comma separated list of ATOM names against the host's Gemfile.lock. Yields an
      # error message (and returns what the block returns) when a name isn't resolved there or
      # the lockfile is missing; otherwise returns { name => "~> X.Y" } in the given order.
      def resolve_dependencies(list)
        names = list.to_s.split(",").map(&:strip).reject(&:empty?).uniq
        return {} if names.empty?

        specs = host_lockfile_specs
        return yield("#{host_lockfile_path} not found: --with needs the host app's resolved versions, run bundle install first.") unless specs

        unknown = names.reject { |name| specs.key?(name) }
        unless unknown.empty?
          return yield("Not resolved by this host app's Gemfile.lock: #{unknown.join(", ")}. Add each Thecore ATOM " \
                       "to the host app first (thecore ADR 0012), or check the name.")
        end

        names.to_h { |name| [name, "~> #{specs[name].version.segments.first(2).join(".")}"] }
      end

      def host_lockfile_path
        File.join(destination_root, "Gemfile.lock")
      end

      # The host app's resolved gems, by name, or nil without a Gemfile.lock.
      def host_lockfile_specs
        return @host_lockfile_specs if defined?(@host_lockfile_specs)

        @host_lockfile_specs =
          if File.exist?(host_lockfile_path)
            Bundler::LockfileParser.new(File.read(host_lockfile_path)).specs.to_h { |spec| [spec.name, spec] }
          end
      end

      # Every gem the chosen dependencies bring, themselves included, from the host's resolution.
      def dependency_closure
        @dependency_closure ||= begin
          specs = host_lockfile_specs || {}
          seen = Set.new
          queue = @dependencies.keys
          until queue.empty?
            name = queue.shift
            next unless seen.add?(name)

            queue.concat(Array(specs[name]&.dependencies).map(&:name))
          end
          seen
        end
      end

      def brings?(gem_name)
        dependency_closure.include?(gem_name)
      end

      def needs_dummy_host_pieces?
        brings?("devise") || brings?("cancancan")
      end

      # Chosen dependencies the host resolves from a gem server other than RubyGems, by server.
      def private_sources
        @dependencies.keys.each_with_object(Hash.new { |h, k| h[k] = [] }) do |name, sources|
          source = host_lockfile_specs[name].source
          next unless source.is_a?(Bundler::Source::Rubygems)

          remotes = source.remotes.map(&:to_s)
          next if remotes.empty? || remotes.any? { |remote| remote.match?(%r{\Ahttps?://rubygems\.org/?\z}) }

          sources[remotes.first] << name
        end
      end

      def rubocop_in_bundle?
        %w[rubocop rubocop-rails].all? { |name| Gem.loaded_specs.key?(name) }
      end

      def licence
        rubygems_host? ? "MIT" : PROPRIETARY_LICENCE
      end

      # MIT-LICENSE names the ATOM's author (Rails writes the git user's name). A proprietary gem
      # has no MIT licence file.
      # Written whole: `rails plugin new` run from a host's bin/rails writes no MIT-LICENSE
      # (thecore_generators#41); the author is written as given (#42).
      def write_licence_file
        path = File.join(atom_root, "MIT-LICENSE")
        if rubygems_host?
          create_file path, "Copyright #{Time.now.year} #{@author}\n\n#{MIT_LICENCE_BODY}", force: true
        else
          remove_file path
        end
      end

      def atom_version
        File.read(File.join(destination_root, atom_root, "lib", file_name, "version.rb"))[/VERSION = "([^"]+)"/, 1]
      end

      # The GitHub thin caller, as in the line's README: publish target and its key only.
      def gempush_yml
        target, secret =
          if rubygems_host?
            ["rubygems", "RUBYGEMS_AUTH_TOKEN"]
          else
            ["https://#{gem_host}/", "GEMS_REPO_CREDENTIALS"]
          end
        <<~YAML
          # Thin caller of the ATOM CI line #{ATOM_CI_LINE} (thecore ADR 0011): lint, Dummy app tests on
          # PostgreSQL, gem SBOM, security (brakeman, bundler-audit) and the licence gate at every push / PR
          # and nightly; a push to release/3 with a new version in lib/#{file_name}/version.rb publishes the gem
          # only when every job is green. CI changes are made on the line, never here. The licence gate is
          # report-only until this ATOM's licence issues are closed: then add `licence-gate: blocking`
          # under `with:`.#{rubygems_host? ? "" : " Needs the GEMS_REPO_CREDENTIALS repository secret: the API key of #{target}."}
          name: ATOM CI

          on:
            push:
            pull_request:
              branches: [release/3]
            schedule:
              - cron: "0 4 * * *" # Nightly, 05:00 Europe/Rome in winter (GitHub cron is UTC)
            workflow_dispatch:

          permissions:
            contents: write # the release moment tags and creates the GitHub release

          jobs:
            atom-ci:
              uses: gabrieletassoni/thecore/.github/workflows/atom-ci.yml@#{ATOM_CI_LINE}
              with:
                publish-target: #{target}
              secrets:
                RUBYGEMS_AUTH_TOKEN: ${{ secrets.#{secret} }}
        YAML
      end

      # The GitLab thin caller, as in the line's README; the nightly is a pipeline schedule.
      def gitlab_ci_yml
        <<~YAML
          # Thin caller of the ATOM CI line #{ATOM_CI_LINE} (thecore ADR 0011): lint, Dummy app tests on
          # PostgreSQL, gem SBOM, security (brakeman, bundler-audit) and the licence gate on every branch
          # pipeline (push, and the nightly pipeline schedule the Nightly watcher creates outside this
          # file). A push to release/3 that changes lib/*/version.rb publishes the gem to the target below
          # only when every job is green (credentials: the BANCOLINI_WRITABLE_GEMS_CREDENTIALS CI/CD
          # variable). The licence gate is report-only until this ATOM's licence issues are closed: then
          # add ATOM_CI_LICENCE_GATE: blocking.
          include:
            - remote: #{ATOM_CI_RAW}/ci/versions.yml
            - remote: #{ATOM_CI_RAW}/ci/gitlab/atom-ci.yml

          variables:
            ATOM_CI_PUBLISH_TARGET: #{rubygems_host? ? "rubygems" : "https://#{gem_host}/"}
        YAML
      end

      # --gem-host, tolerating a scheme and a trailing slash (a URL copied from a browser).
      def gem_host
        options[:gem_host].to_s.strip.sub(%r{\Ahttps?://}i, "").chomp("/").downcase
      end

      def published_gem_location
        return "" if rubygems_host?

        %( inside the `source "https://#{gem_host}/" do ... end` block)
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
