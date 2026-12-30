require "rails/generators/named_base"
require "rails/version"
require "generators/thecore/exit_on_failure"
require "generators/thecore/tty_detection"
require "generators/thecore/repo_files"
require "generators/thecore/trusted_publisher"
require "generators/thecore/host_bundle"
require "generators/thecore/line_rubocop"
require "generators/thecore/model_concerns_initializer"
require "shellwords"
require "yaml"
require "set"
require "bundler"

module Thecore
  module Generators
    # `thecore:atom NAME` (thecore_generators#20, ADR 0006 in thecore; content only since #57): a complete
    # ATOM, an engine on the ATOM CI line, in `<destination_root>/<name>`. It writes content only: no git
    # repository, no forge project, no host Gemfile entry (`thecore-workspace add-atom --new` does those).
    #
    # It runs outside any Rails app, from the folder that will hold the ATOM: the `thecore-atom`
    # executable of this gem (exe/thecore-atom) starts it with the current directory as destination
    # root; `thecore-workspace add-atom --new` runs it in the Workspace's `atoms/` folder. From inside a
    # Rails app (`bin/rails g thecore:atom`) it refuses, since the ATOM would land inside the app.
    class AtomGenerator < Rails::Generators::NamedBase
      extend Thecore::Generators::ExitOnFailure

      desc "Creates a Thecore ATOM in ./NAME, outside any Rails app (run it with the thecore-atom executable): an " \
        "engine on the ATOM CI line with the CI of the chosen forge, its Dummy app on PostgreSQL and CLAUDE.md. " \
        "No git repository and no host Gemfile entry. NAME is underscored, as Rails does: my-atom becomes ./my_atom " \
        "and the gem my_atom."

      class_option :non_interactive, type: :boolean, default: false,
        desc: "Skip all interactive prompts; every required value must be supplied " \
              "via --summary/--description/--author/--email/--url, and the Thecore " \
              "dependencies come only from --with (none when it is left out)"
      class_option :forge, type: :string, default: nil,
        desc: "The forge that will host the ATOM, github or gitlab: its CI file is written for it " \
              "(required with --non-interactive, asked otherwise)"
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
              "--with=thecore_backend_commons,thecore_settings). Each one must be resolved by the " \
              "--lockfile and is declared in the gemspec at ~> X.Y of that version (thecore ADR 0012). " \
              "Interactively it is a prompt; empty means none"
      class_option :lockfile, type: :string, default: "Gemfile.lock",
        desc: "The Gemfile.lock whose versions resolve --with (a host app's, e.g. ../apps/my_app/Gemfile.lock), " \
              "relative to the current directory"

      class_option :gem_host, type: :string, default: RepoFiles::RUBYGEMS_HOST,
        desc: "Where the ATOM's gem is published: rubygems.org (the default, as for the base " \
              "thecore_* gems, MIT) or a private gem server's host name (e.g. gems.example.com, " \
              "first-party proprietary licence). Sets the gemspec's allowed_push_host and the " \
              "CI caller's publish target to match"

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
      DEPENDENCIES_PROMPT = "Thecore ATOMs this ATOM depends on (comma separated, empty for none):"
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

      # Same file as the base ATOMs' test/support/junit_report.rb.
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

      # Gemfile.lock stays untracked (the nightly resolves fresh dependencies), and so do the build and
      # Dummy app runtime files and secrets; RepoFiles.gitignore_block adds what every Thecore repo
      # ignores (the Workspace's alternative Gemfile pair, rubocop's and the line's local files).
      GITIGNORE_CONTENT = <<~GITIGNORE
        # ATOMs commit no Gemfile.lock: the ATOM CI line's nightly resolves fresh dependencies.
        Gemfile.lock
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

      # An ATOM is its own repo, next to the apps that use it (the Workspace's `atoms/`), never inside
      # one: from a Rails app's root (`bin/rails g thecore:atom`) it would land in the app.
      def ensure_not_inside_an_app!
        return unless File.exist?(File.join(destination_root, "config", "application.rb"))

        raise Thor::Error,
          "#{destination_root} is a Rails app: an ATOM is created outside any app, in the folder that will " \
          "hold it (the Workspace's atoms/). Run `thecore-atom #{file_name} ...` there, or " \
          "`thecore-workspace add-atom --new #{file_name}`."
      end

      # `rails plugin new`'s own `-f` (force) suppresses its normal file-collision prompt, so without
      # this guard a name colliding with an existing ATOM would silently overwrite its working tree with
      # freshly generated plugin skeleton files.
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
        unless options[:forge].nil? || RepoFiles.forge(options[:forge])
          raise Thor::Error, "--forge=#{options[:forge]} is not a forge - pass #{RepoFiles::FORGES.join(" or ")}."
        end
        return unless effectively_non_interactive?

        missing = REQUIRED_STRING_FIELDS.reject { |key, valid| valid.call(options[key]) }.keys
        missing << "forge" if options[:forge].nil?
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
        @forge = RepoFiles.forge(options[:forge]) ||
                 RepoFiles.forge(ask("Which forge will host the ATOM (its CI is written for it)?",
                   limited_to: RepoFiles::FORGES))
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

      # `rails plugin new <absolute path> -fG --skip-gemfile-entry --skip-hotwire --full` (createATOM.js's
      # flags), plus `--database=postgresql` (PostgreSQL is the only database Thecore targets, the
      # default Dummy app is SQLite), `--skip-ci` (the ATOM CI line is the CI, #create_ci_files) and
      # `--skip-bundle` (nothing is fetched while generating, #57: the ATOM bundles at its first
      # `bundle install`). The railties running this generator run it, with the running Ruby, from the
      # destination root; the path is absolute (#41, GEN-040) and Shellwords-escaped, although
      # #validate_atom_name! already restricts the name to a shell-safe set.
      def create_rails_engine
        atom_path = File.join(destination_root, atom_root)
        rails = Shellwords.join([Gem.ruby, Gem.bin_path("railties", "rails", Rails::VERSION::STRING)])
        inside(".") do
          run("#{rails} plugin new #{Shellwords.escape(atom_path)} -fG --skip-gemfile-entry --skip-hotwire --full " \
              "--database=postgresql --skip-ci --skip-bundle", abort_on_failure: true)
        end
      end

      # The standard database.yml of the Thecore Workspace (thecore_devcontainer spec 2, the same as a
      # host app's): `<name>_dev`/`<name>_test` after the ATOM's folder, the server from the PG*
      # variables, DATABASE_URL winning when set. Rails' postgresql template names them `dummy_*`.
      def configure_dummy_database
        create_file File.join(atom_root, "test/dummy/config/database.yml"), RepoFiles.database_yml, force: true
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
      # 2 of these 11 that #create_scaffold_files and #create_locale_files populate
      # with a real file moments later, entirely so).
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

      # Only the thin caller of the ATOM CI line for the chosen forge (thecore ADR 0011/0012): lint, Dummy
      # app tests with the coverage floor, SBOM, security, practices, pins and the licence gate, all
      # blocking, at push/PR, release and nightly. The only input is the publish target (--gem-host). The
      # GitHub nightly is the caller's schedule; the GitLab one a pipeline schedule. The coverage floor
      # starts at what the generated ATOM measures, raised by hand, never lowered.
      def create_ci_files
        RepoFiles.atom_ci(gem_name: file_name, forge: @forge, gem_host: gem_host).each do |path, content|
          create_file File.join(atom_root, path), content
        end
        create_file File.join(atom_root, ".coverage-floor.yml"), RepoFiles.coverage_floor_yml(:atom)
      end

      # The line's rubocop base, inherited by URL (LineRubocop); rubocop's download of the base and
      # the files the line's scripts write locally stay out of git, and so does Gemfile.lock (the nightly
      # resolves fresh dependencies). No brakeman or bundler-audit ignore file: one is added only when a
      # finding is accepted rather than fixed.
      def create_lint_files
        LineRubocop.files(:atom).each { |path, content| create_file File.join(atom_root, path), content }
        create_file File.join(atom_root, ".gitignore"), "#{GITIGNORE_CONTENT}#{RepoFiles.gitignore_block}"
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
          "  # The Rails line of the ATOM CI line #{RepoFiles::ATOM_CI_LINE} (thecore ADR 0012), the only one this gem is",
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
      # first push): a documented top-level module, and an engine route block that isn't empty. The engine
      # class passes while it is empty, and gets its comment now for the first line written in it (GEN-084).
      # The block form of gsub_file writes the free text as given: a replacement string would expand
      # backreferences such as `\0` (thecore_generators#42, GEN-048).
      def prepare_sources_for_lint
        summary = @summary.to_s.gsub(/\s+/, " ")
        gsub_file(File.join(atom_root, "lib", "#{file_name}.rb"), /^module #{class_name}$/) do
          "# #{summary}\nmodule #{class_name}"
        end
        gsub_file(File.join(atom_root, "lib", file_name, "engine.rb"), /^( *)(?=class Engine < )/) do |indent|
          "#{indent}# #{ModelConcernsInitializer::COMMENTS.fetch("Engine")}\n#{indent}"
        end
        gsub_file File.join(atom_root, "config/routes.rb"), /\.routes\.draw do\nend/,
          ".routes.draw do\n  # This ATOM's routes.\nend"
      end

      # Rails' templates follow its omakase style, not the line's rubocop base: rubocop autocorrects them,
      # so the first push is lint-clean. rubocop and rubocop-rails come from the running bundle when it has
      # them, else from the installed gems (the dev image's, at the line's versions when installed).
      # The line's base is read from this gem's copy, so nothing is downloaded (GEN-076). Without rubocop the
      # ATOM is left as generated, and a yellow `lint` status says so.
      def autocorrect_lint
        command = rubocop_command
        unless command
          return say_status(:lint, "rubocop and rubocop-rails are not installed: run `rubocop -A` in " \
            "#{atom_root} before the first push (the ATOM CI line lints every push)", :yellow)
        end

        clean = LineRubocop.autocorrect(:atom) do |arguments|
          inside(atom_root) { run("#{command} #{arguments}", abort_on_failure: false) }
        end
        return if clean

        say_status :lint, "rubocop left offences in #{atom_root}: fix them before the first push " \
          "(the ATOM CI line lints every push)", :yellow
      end

      # The slim CLAUDE.md, from this gem (#57): what the ATOM is, its commands, its peculiarities.
      def create_claude_md
        content = RepoFiles.atom_claude_md(gem_name: file_name, summary: @summary, forge: @forge, gem_host: gem_host)
        create_file File.join(atom_root, "CLAUDE.md"), content, force: true
      end

      # What comes next is the caller's (`thecore-workspace add-atom --new` does all of it): this
      # generator creates no git repository, no forge project and no host Gemfile entry (#57).
      def print_next_steps
        say_status :next_steps, <<~MSG.strip, :yellow
          #{file_name} is in #{File.join(destination_root, atom_root)}, content only: no git repository, no remote, no app uses it yet.
          Its own tests, as the ATOM CI line runs them: cd #{atom_root} && bundle install && #{RepoFiles::ATOM_CREATE_TEST_DATABASE} && #{RepoFiles::ATOM_RUN_TESTS}
          Its CI is #{RepoFiles.atom_ci_file(@forge)} on the ATOM CI line #{RepoFiles::ATOM_CI_LINE}; an app uses it as gem "#{file_name}", "~> <major.minor>"#{published_gem_location}.#{trusted_publishing_steps}
        MSG
      end

      private

      # Parses a comma separated list of ATOM names against the host's Gemfile.lock. Yields an
      # error message (and returns what the block returns) when a name isn't resolved there or
      # the lockfile is missing; otherwise returns { name => "~> X.Y" } in the given order.
      def resolve_dependencies(list)
        names = list.to_s.split(",").map(&:strip).reject(&:empty?).uniq
        return {} if names.empty?

        specs = host_lockfile_specs
        unless specs
          return yield("#{host_lockfile_path} not found: --with needs a host app's resolved versions (--lockfile), " \
                       "run bundle install there first.")
        end

        unknown = names.reject { |name| specs.key?(name) }
        unless unknown.empty?
          return yield("Not resolved by #{host_lockfile_path}: #{unknown.join(", ")}. Add each Thecore ATOM " \
                       "to the host app first (thecore ADR 0012), or check the name.")
        end

        names.to_h { |name| [name, "~> #{specs[name].version.segments.first(2).join(".")}"] }
      end

      def host_lockfile_path
        File.expand_path(options[:lockfile].to_s, destination_root)
      end

      # The host app's resolved gems, by name, or nil without a Gemfile.lock.
      def host_lockfile_specs
        return @host_lockfile_specs if defined?(@host_lockfile_specs)

        @host_lockfile_specs =
          if File.exist?(host_lockfile_path)
            HostBundle.specs(host_lockfile_path).to_h { |spec| [spec.name, spec] }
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
          next if remotes.empty? || remotes.any? { |remote| RepoFiles.rubygems_host?(host_of(remote)) }

          sources[remotes.first] << name
        end
      end

      # rubocop with rubocop-rails: the running bundle's, else the installed gems' (the line's versions
      # when installed), outside any bundle; nil when either is missing.
      def rubocop_command
        if %w[rubocop rubocop-rails].all? { |name| Gem.loaded_specs.key?(name) }
          return "BUNDLE_GEMFILE=#{Shellwords.escape(Bundler.default_gemfile.to_s)} bundle exec rubocop"
        end

        installed = %w[rubocop rubocop-rails].to_h { |name| [name, Gem::Specification.find_all_by_name(name)] }
        return nil if installed.values.any?(&:empty?)

        version = installed["rubocop"].map(&:version).include?(Gem::Version.new(RepoFiles::RUBOCOP_VERSION)) ? RepoFiles::RUBOCOP_VERSION : nil
        "env -u BUNDLE_GEMFILE -u RUBYOPT #{Shellwords.join([Gem.ruby, Gem.bin_path("rubocop", "rubocop", *version)])}"
      end

      def licence
        rubygems_host? ? "MIT" : RepoFiles::PROPRIETARY_LICENCE
      end

      # MIT-LICENSE names the ATOM's author (Rails writes the git user's name). A proprietary gem
      # has no MIT licence file.
      # Written whole: `rails plugin new` run from a host's bin/rails writes no MIT-LICENSE
      # (thecore_generators#41); the author is written as given (#42).
      def write_licence_file
        path = File.join(atom_root, "MIT-LICENSE")
        if rubygems_host?
          create_file path, RepoFiles.mit_licence(@author), force: true
        else
          remove_file path
        end
      end

      # In either quote style: Rails writes double quotes, the line's cops single ones.
      def atom_version
        File.read(File.join(destination_root, atom_root, "lib", file_name, "version.rb"))[/VERSION = (["'])(.+?)\1/, 2]
      end

      # --gem-host, tolerating a scheme and a trailing slash (a URL copied from a browser).
      def gem_host
        host_of(options[:gem_host])
      end

      def host_of(server)
        server.to_s.strip.sub(%r{\Ahttps?://}i, "").chomp("/").downcase
      end

      def published_gem_location
        return "" if rubygems_host?

        %( inside the `source "https://#{gem_host}/" do ... end` block)
      end

      def rubygems_host?
        RepoFiles.rubygems_host?(gem_host)
      end

      # A RubyGems ATOM on GitHub publishes through trusted publishing: what to register first (GEN-086).
      def trusted_publishing_steps
        return "" unless rubygems_host? && @forge == "github"

        "\n#{TrustedPublisher.pending(gem_name: file_name, url: @url)}"
      end

      # The ATOM's folder, relative to the destination root.
      def atom_root
        file_name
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
