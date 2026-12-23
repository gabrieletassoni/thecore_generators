# frozen_string_literal: true

require 'erb'
require_relative '../../thecore_generators/version'

module Thecore
  module Generators
    # The files a new Thecore repo gets from its first commit (thecore_devcontainer#76, spec 3 of the
    # Thecore Workspace): the standard `database.yml`, the slim `CLAUDE.md`, the CI of the chosen forge
    # taking every job of the ATOM CI line, the coverage floor and the ignore entries. Shared by the App
    # template (lib/templates/app_template.rb) and `thecore:atom`, so a host app and an ATOM get the same
    # conventions. Everything here ships in the gem: nothing is fetched, so the same gem version always
    # writes the same files. The files themselves are under repo_files/.
    module RepoFiles
      # The forges a repo's CI is written for: GitHub Actions or GitLab CI.
      FORGES = %w[github gitlab].freeze
      # The ATOM CI line every generated repo calls (thecore ADR 0011), and the release branch it treats
      # as the release moment.
      ATOM_CI_LINE = 'atom-ci/v3'
      LINE_REPO = 'gabrieletassoni/thecore'
      ATOM_CI_RAW = "https://raw.githubusercontent.com/#{LINE_REPO}/#{ATOM_CI_LINE}".freeze
      RELEASE_BRANCH = 'release/3'
      # rubocop and rubocop-rails at the versions of the line's ci/versions.yml (its lint job): a host
      # app bundles them for `rubocop -A` and the editor, and lints with the same cops as CI.
      RUBOCOP_VERSION = '1.93.0'
      RUBOCOP_RAILS_VERSION = '2.38.0'
      # The alternative Gemfile pair `thecore-workspace link` writes next to the real one (thecore_devcontainer
      # spec 3): never committed.
      WORKSPACE_GEMFILE = 'Gemfile.workspace'

      # The coverage floor a new repo starts with (.coverage-floor.yml): the line's test job fails below
      # it, and the host test job also when it is lowered (thecore#55). A deliberate start value below
      # what a freshly generated repo measures on the line (an app with its health check test: 100% line
      # and branch; an ATOM: 71.42% line, since its version.rb loads with the gemspec before SimpleCov
      # starts, 100% branch), so the first pipeline is green. Raised by hand as tests are written,
      # never lowered.
      COVERAGE_FLOOR = { 'line' => 70, 'branch' => 80 }.freeze

      TEMPLATES = File.expand_path('repo_files', __dir__)

      module_function

      # The MIT licence of Rails' plugin template (railties' MIT-LICENSE.tt), for the given holder.
      def mit_licence(holder)
        "Copyright #{Time.now.utc.year} #{holder}\n\n#{template('mit_licence_body.txt')}"
      end

      # The forge named by a caller (`github`, `gitlab`, any case, blanks stripped), or nil.
      def forge(value)
        name = value.to_s.strip.downcase
        FORGES.include?(name) ? name : nil
      end

      def thecore_generators_requirement
        "~> #{Gem::Version.new(ThecoreGenerators::VERSION).segments.first(2).join('.')}"
      end

      # The standard database.yml of thecore_devcontainer spec 2, for a host app and an ATOM's Dummy app
      # alike. Development and test are `<base>_dev` and `<base>_test`, where the base is the folder
      # directly under a Workspace's `apps/`, `atoms/` or `worktrees/` that holds the Rails root, else the
      # git work tree's root folder (CI, a lone clone), with `-` turned into `_`. The server comes from
      # libpq's PG* variables (the Workspace's `db`, the CI service). Production takes only DATABASE_URL,
      # and DATABASE_URL, when set, wins everywhere, as Rails does. Copied as is: its ERB runs in the app.
      def database_yml
        template('database.yml')
      end

      # Ignore entries every generated repo adds: the alternative Gemfile pair of `thecore-workspace
      # link`, rubocop's download of the line's base, and what the line's scripts write when run locally.
      def gitignore_block
        template('gitignore')
      end

      def coverage_floor_yml
        render('coverage-floor.yml.erb')
      end

      # The line's rubocop base, inherited by URL (thecore ADR 0011); `--ignore-parent-exclusion` goes in
      # `.rubocop`. ATOMs also disable Gemspec/RequireMFA: the line publishes with an API key.
      def rubocop_yml(kind)
        render('rubocop.yml.erb', kind: kind)
      end

      # A host app's CI for its forge: every job of the ATOM CI line, blocking. Returns { path => content }.
      # The licence is the app's own (an SPDX id or expression), which its SBOM declares and the licence
      # gate checks.
      def app_ci(forge, app_name, licence)
        locals = { app_name: app_name, licence: licence }
        locals[:line_steps] = render('_line_steps.yml.erb').chomp if forge == 'github'
        { ci_file(forge) => render("app_#{known_forge!(forge)}_ci.yml.erb", **locals) }
      end

      # An ATOM's thin caller of the line for its forge, licence gate blocking. Returns { path => content }.
      def atom_ci(forge, gem_name, gem_host)
        path = known_forge!(forge) == 'github' ? '.github/workflows/gempush.yml' : '.gitlab-ci.yml'
        { path => render("atom_#{forge}_ci.yml.erb", **atom_ci_locals(gem_name, gem_host)) }
      end

      def atom_ci_locals(gem_name, gem_host)
        target = publish_target(gem_host)
        rubygems = gem_host == 'rubygems.org'
        {
          gem_name: gem_name, gem_host: gem_host, target: target,
          secret: rubygems ? 'RUBYGEMS_AUTH_TOKEN' : 'GEMS_REPO_CREDENTIALS',
          needs_secret: rubygems ? '' : " Needs the GEMS_REPO_CREDENTIALS repository secret: the API key of #{target}."
        }
      end

      def ci_file(forge)
        forge == 'github' ? '.github/workflows/ci.yml' : '.gitlab-ci.yml'
      end

      def publish_target(gem_host)
        gem_host == 'rubygems.org' ? 'rubygems' : "https://#{gem_host}/"
      end

      # The slim CLAUDE.md of a host app: what it is, its commands, its peculiarities. The working rules
      # live once in the Workspace (its CLAUDE.md and rule pages), never restated here.
      def app_claude_md(app_name, forge, licence)
        render('app_claude.md.erb', app_name: app_name, forge: forge, licence: licence)
      end

      # The slim CLAUDE.md of an ATOM, from this gem (never fetched).
      def atom_claude_md(gem_name, summary, forge, gem_host)
        render('atom_claude.md.erb', gem_name: gem_name, summary: summary, forge: forge, gem_host: gem_host)
      end

      def known_forge!(forge)
        return forge if FORGES.include?(forge)

        raise ArgumentError, "unknown forge #{forge.inspect}: #{FORGES.join(' or ')}"
      end

      def template(name)
        File.read(File.join(TEMPLATES, name))
      end

      # Renders repo_files/<name> with the locals; the module's constants and methods are in scope.
      def render(name, **locals)
        RenderContext.new(locals).result_of(template(name))
      end

      # The scope a template renders in: the locals as methods, plus RepoFiles' constants and functions.
      class RenderContext
        include RepoFiles

        def initialize(locals)
          locals.each { |key, value| define_singleton_method(key) { value } }
        end

        def result_of(source)
          ERB.new(source, trim_mode: '-').result(binding)
        end
      end
    end
  end
end
