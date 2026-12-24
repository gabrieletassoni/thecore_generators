# frozen_string_literal: true

# Thecore 3 Application Template (thecore_generators#17/#18, content only since #57): the Gemfile
# stack, the Thecore 3 runtime and the files a new host app has from its first commit (the
# standard database.yml, the slim CLAUDE.md, the CI of the chosen forge taking every job of the
# ATOM CI line, the coverage floor, the ignore entries). It writes no devcontainer: the Thecore
# Workspace owns it (thecore_devcontainer spec 2). Nothing is fetched: everything ships in this gem,
# so the same gem version always writes the same app.
#
# Run from the installed gem (`thecore-workspace add-app --new` does, from the version the dev image
# pins), never from a URL of a moving branch:
#
#   THECORE_APP_TEMPLATE_FORGE=github THECORE_APP_TEMPLATE_LICENCE=MIT rails new myapp --database=postgresql \
#     -m "$(dirname "$(gem which thecore_generators)")/templates/app_template.rb"

require File.expand_path("../generators/thecore/app_template_settings", __dir__)
require File.expand_path("../generators/thecore/line_rubocop", __dir__)

# --- The switches, before anything is written (thecore_generators#23/#47/#57) ---------------------
# Thecore::Generators::AppTemplateSettings reads them: THECORE_APP_TEMPLATE_NON_INTERACTIVE (explicit
# only, never guessed from a missing TTY, since `rails new` gives the template a pipe for stdin also
# when a person answers), THECORE_APP_TEMPLATE_RUN_INSTALLERS (true/false: the installer chain),
# THECORE_APP_TEMPLATE_FORGE (github/gitlab: the CI file) and THECORE_APP_TEMPLATE_LICENCE (the app's
# own licence, which its SBOM declares: an SPDX id or expression, or `proprietary`). Non-interactively
# all three are required; interactively an unset one is asked. A wrong value aborts before any write.
settings = Thecore::Generators::AppTemplateSettings
repo_files = Thecore::Generators::RepoFiles
begin
  run_setup_now = settings.run_installers(ENV)
  forge = settings.forge(ENV)
  licence = settings.licence(ENV)
rescue settings::Error => e
  abort(e.message)
end
if run_setup_now.nil?
  run_setup_now = yes?(
    "Run `bundle install` and the standard installer generators (devise, rails_admin, " \
    "active_storage, action_text, action_mailbox, erd, thecore_backend_commons, thecore_background_jobs) now? (y/n)"
  )
end
forge ||= repo_files.forge(ask("Which forge will host this app (its CI is written for it)?",
                               limited_to: repo_files::FORGES))
until licence
  answer = ask("Which licence does this app have (an SPDX id such as MIT, or proprietary)?")
  abort("No licence given for this app -- aborting the app template") if answer.nil?
  licence = repo_files.licence(answer)
  say_status :error, "#{answer.inspect} is neither an SPDX id or expression nor `proprietary`", :red unless licence
end

# --- Core Gemfile stack ------------------------------------------------------
# Always added, uncommented — every Thecore host app needs these (see thecore's own
# CLAUDE.md/GUIDE.md, "Standard Gem Stack").
gem "devise"
gem "cancancan"
gem "rails_admin"
# `rails_admin:install --asset=sprockets` (below) also unconditionally appends its own
# `gem 'sassc-rails'` line via its `configure_for_sprockets` step -- verified against
# the installed rails_admin 3.3.0 source, that step does nothing else. The resulting
# duplicate is harmless (empirically confirmed: `bundle lock` against two identical,
# unconstrained `gem` lines warns "lists the gem more than once" but resolves and
# exits 0) -- not worth a fragile post-install dedupe for a cosmetic Gemfile wart, and
# this declaration must stay regardless, since sassc-rails needs to be active even
# when the installer chain below is declined.
gem "sassc-rails"

# --- Floors and pins ----------------------------------------------------------
# One way to pin an ATOM (thecore_devcontainer#67, checked by the ATOM CI line's pins job from the
# first pipeline, thecore#54): `"~> MAJOR.MINOR"`, never a patch-level floor. Each minor is the first
# one at or above the release carrying a fix new apps depend on, so a `bundle update --conservative`
# from an old lock can't stay below it (ADR 0001 in thecore only needed model_driven_api 3.9 /
# thecore_ui_rails_admin 3.8, for DefaultModuleRegistry):
#   - model_driven_api 3.14 (3.13.2): JSON with `include:` works on Rails 8.1 (older ones raise
#     FrozenError there); since 3.13.1 the generic API no longer instantiates the class named by the
#     request path (any JWT could run `Tempfile.new` through `GET /api/v2/tempfiles`).
#   - thecore_ui_rails_admin 3.9 (3.8.7): RailsAdmin's User create form answered 500 under Devise 5.
gem "model_driven_api", "~> 3.14"
gem "thecore_ui_rails_admin", "~> 3.9"
# All three already arrive as dependencies of the two gems above; listed only for their floors.
#   - thecore_backend_commons 3.16: Action Cable on Solid Cable in the app's own database (ADR 0017
#     in thecore, stage 2; its `thecore_backend_commons:install` writes cable.yml). It also carries
#     Rails 8.1 support (rails-i18n 8), ActionCable JWT verification and roo 3 (rubyzip >= 3.4).
#   - thecore_background_jobs 3.3: jobs on Solid Queue in the app's own database (ADR 0017, stage 1;
#     its `thecore_background_jobs:install` writes bin/jobs), every framework job on a queue the worker
#     polls. No job is retried by default (THECORE_JOB_RETRIES changes it).
#   - thecore_auth_commons 3.7 (3.6.3): OAuth login takes the identity only from OmniAuth's verified
#     data, never from request params; no fixed initial admin password.
gem "thecore_backend_commons", "~> 3.16"
gem "thecore_background_jobs", "~> 3.3"
gem "thecore_auth_commons", "~> 3.7"
# `rails new` already declares rails and puma: their lines are rewritten, since a second
# `gem` line with a different requirement is a Bundler error.
#   - rails 8.1.4.1: new apps start on Rails 8.1, the first release with the 2026-11-04 security
#     fixes. `~> 8.1.4` keeps it below 8.2, which the 3.x ATOMs don't support.
#   - puma 7.2.1: fixes the PROXY protocol v1 CVE-2026-47736/47737.
gsub_file "Gemfile", /^gem ["']rails["'].*$/, 'gem "rails", "~> 8.1.4", ">= 8.1.4.1"'
gsub_file "Gemfile", /^gem ["']puma["'].*$/, 'gem "puma", ">= 7.2.1"'
gem "rails-erd", group: :development
# image_processing 2.x: operation names from user input can no longer run code (GHSA-jm85-wxjw-3vv5,
# GHSA-v99p-m5vm-fqqc, fixed in 2.0.3), which `rails new`'s `~> 1.2` would keep. Since 2.0 the processor
# is a soft dependency: ruby-vips, Rails' default variant processor, loaded only when a variant is made.
gsub_file "Gemfile", /^gem ["']image_processing["'].*$/, %(gem "image_processing", "~> 2.3"\ngem "ruby-vips", require: false)

# Lint with the ATOM CI line's cops (.rubocop.yml below), at the versions its lint job installs,
# instead of Rails' omakase style: `bundle exec rubocop` locally is what CI runs.
gsub_file "Gemfile", /^\s*# Omakase Ruby styling.*\n/, ""
gsub_file "Gemfile", /^\s*gem ["']rubocop-rails-omakase["'].*\n/, ""
gem "rubocop", repo_files::RUBOCOP_VERSION, require: false, group: [:development, :test]
gem "rubocop-rails", repo_files::RUBOCOP_RAILS_VERSION, require: false, group: [:development, :test]

# thecore_generators itself is dev-tooling only (it hooks `rails g model`/`migration`, ADR 0002 in
# thecore): never a runtime dependency. Pinned at the minor of the version running this template.
gem "thecore_generators", repo_files.thecore_generators_requirement, group: :development

# --- Optional ecosystem gems, discoverable but off by default ---------------
# Each of these publishes to RubyGems.org but isn't needed by every app, so it starts commented out
# with a one-line description: uncomment only the ones this project actually needs. The ones already
# in the bundle as dependencies are named, not offered.
append_to_file "Gemfile", <<~RUBY

  # Already in the bundle as dependencies of the gems above, so don't add them:
  #   thecore_settings (via thecore_auth_commons)
  #   thecore_ui_commons (via thecore_ui_rails_admin)

  # The rest of the generic Thecore ecosystem — uncomment only what you need.
  # gem "thecore_print_commons", "~> 3.0" # Shared PDF/print generation helpers
  # gem "thecore_tcp_debug", "~> 3.0" # TCP-level debugging/diagnostics support
  # gem "thecore_download_documents", "~> 3.0" # Document download support
  # gem "thecore_dataentry_commons", "~> 3.0" # Shared data-entry UI helpers
RUBY

# --- No root Dockerfile ------------------------------------------------------
# `rails new` writes a Kamal-style root `Dockerfile` plus the
# `bin/docker-entrypoint` it runs. The Thecore build script (`app-compile.sh` in
# thecore_devcontainer) prefers a root `Dockerfile` whenever one exists, so keeping
# Rails' one would make CI build the app with it instead of the Thecore Dockerfile
# (`/etc/thecore/docker/Dockerfile`), which every Thecore 3 host app uses.
# Removed here, not in the extension, so both "Create an App" and a bare
# `rails new -m` get it. `.dockerignore` is left alone: the Thecore Dockerfile's
# `ADD .` honours it.
remove_file "Dockerfile"
remove_file "bin/docker-entrypoint"

# The files below repeat what `thecore:atom` writes into an ATOM's dummy app (atom_generator.rb).

# --- Devise's ORM hook, before anything boots the app ------------------------
# thecore_backend_commons and thecore_auth_commons load `User` while the app boots, and `User`
# calls `devise`, which only exists once "devise/orm/active_record" is required. Devise's own
# initializer requires it, but `devise:install` (below) has to boot the app to write it, and so
# do Rails' own `importmap:install` and any later `bin/rails` command: without this file every
# one of them fails with "undefined method `devise' for class User". Kept after the install
# too; requiring the hook a second time from config/initializers/devise.rb is a no-op.
create_file "config/initializers/00_devise_orm.rb", <<~RUBY, skip: true
  # Loads Devise's ActiveRecord hook before the Thecore engines load `User` at boot.
  require "devise/orm/active_record"
RUBY

# --- The app's Ability, before anything boots the app -------------------------
# thecore_auth_commons references `Ability` while the app boots, so `cancan:ability` (which
# boots it to run) could never write it. The Thecore 3 host apps' Ability, written directly:
# permissions come from thecore_auth_commons' Role/Permission system, never from rules here.
create_file "app/models/ability.rb", <<~RUBY, skip: true
  # frozen_string_literal: true

  # CanCanCan ability class. Permissions in this application are managed through
  # the Role / Permission / Predicate system provided by thecore_auth_commons,
  # which populates abilities at runtime via its own hooks. This class is
  # intentionally left empty — adding rules here would bypass that system.
  class Ability
    include CanCan::Ability

    def initialize(user); end
  end
RUBY

# --- The Thecore 3 runtime, not Rails 8's defaults (#27, #29) -----------------
# release/3 apps run the Thecore 3 runtime (ADR 0017 in thecore): jobs on Solid Queue
# (thecore_background_jobs sets the production adapter) and Action Cable on Solid Cable, both in
# the app's one production database (a Thecore deploy has one), no Sidekiq and no Redis, built
# with the Thecore Dockerfile. Solid Queue and Solid Cable come as dependencies of the Thecore
# ATOMs, with their tables in the ATOMs' migrations and their config written by the ATOMs' install
# generators (installer chain below), never Rails' multi-database Solid setup; Solid Cache, Kamal
# and Thruster are not used. The result is what `rails new --skip-solid --skip-kamal
# --skip-thruster` writes, except SSL (`--skip-kamal` would also turn on `force_ssl`/
# `assume_ssl`, while a Thecore installation terminates SSL at its proxy, so they stay commented
# out) and cable.yml (below). Done here, not left to the caller, so "Create App" and a bare
# `rails new -m` give the same app; Rails 7.2's `rails new` writes none of it.
#
# The skeleton is already written when the template runs, but Rails' own `run_kamal` (`kamal
# init`, config/deploy.yml, .kamal/) and `run_solid` (the solid_*:install commands, which write
# config/{queue,cache,recurring}.yml, db/*_schema.rb, bin/jobs, the Solid lines of
# production.rb and cable.yml) run after it: the same switches skip them, as Rails' own
# implied options do.
self.options = options.merge(skip_solid: true, skip_kamal: true, skip_thruster: true).freeze
gsub_file "Gemfile", /^# Use the database-backed adapters for Rails\.cache.*\n/, ""
gsub_file "Gemfile", /^# Deploy this application anywhere as a Docker container.*\n/, ""
gsub_file "Gemfile", /^# Add HTTP asset caching\/compression and X-Sendfile.*\n/, ""
gsub_file "Gemfile", /^gem ["'](solid_cache|solid_queue|solid_cable|kamal|thruster)["'].*\n\n?/, ""
# The standard database.yml of the Thecore Workspace (thecore_devcontainer spec 2), replacing Rails' one
# (whose production section also has the cache/queue/cable databases): development and test named
# after the app's folder, the server from the PG* variables, production only from DATABASE_URL.
create_file "config/database.yml", repo_files.database_yml, force: true
if File.exist?(File.join(destination_root, "config/puma.rb"))
  gsub_file "config/puma.rb", /^# Run the Solid Queue supervisor inside of Puma.*\nplugin :solid_queue.*\n\n?/, ""
  # No `workers` line, ever: the environment decides (thecore_devcontainer ADR 0011, #56).
  insert_into_file "config/puma.rb", after: /^# for each available processor\.\n/ do
    <<~RUBY
      #
      # In a Thecore image the backend's entrypoint sets WEB_CONCURRENCY from the
      # container's memory and CPU limits: leave `workers` out of this file, so the
      # environment always decides (thecore_devcontainer ADR 0011).
    RUBY
  end
end
gsub_file ".dockerignore", /^# Ignore Kamal files\.\n(?:\/.*\n)+\n?/, "" if File.exist?(File.join(destination_root, ".dockerignore"))
remove_file "bin/thrust"

# Action Cable on Solid Cable, not the Redis adapter (REDIS_URL) `--skip-solid` writes: the same
# file `thecore_backend_commons:install` writes in the installer chain below, so the app has it
# even when the chain is declined (the template can't run the generator before the bundle).
# The template tests compare it with that generator's template, byte for byte.
if File.exist?(File.join(destination_root, "config/cable.yml"))
  create_file "config/cable.yml", <<~YAML, force: true
    # Action Cable adapters (thecore_backend_commons, thecore ADR 0017 stage 2). Production: Solid Cable,
    # its table (solid_cable_messages, from the gem's migration) in the app's own database, no
    # connects_to: the web process and the job worker broadcast to the same table, every web process
    # polls it. Written by `bin/rails generate thecore_backend_commons:install`.
    development:
      adapter: async

    test:
      adapter: test

    production:
      adapter: solid_cable
      polling_interval: 0.1.seconds
      message_retention: 1.day
  YAML
end

# --- Action Cable base classes ----------------------------------------------
# Rails 8 no longer generates app/channels/application_cable (7.2 did), but
# thecore_backend_commons includes its JWT cable authentication into
# ApplicationCable::Connection at boot and its channels subclass
# ApplicationCable::Channel: without them the app raises NameError when it starts.
# `skip: true` keeps the ones an older `rails new` already wrote.
create_file "app/channels/application_cable/connection.rb", <<~RUBY, skip: true
  module ApplicationCable
    class Connection < ActionCable::Connection::Base
    end
  end
RUBY
create_file "app/channels/application_cable/channel.rb", <<~RUBY, skip: true
  module ApplicationCable
    class Channel < ActionCable::Channel::Base
    end
  end
RUBY

# --- The files a new repo has from its first commit (#57) ---------------------------------------
# Written from this gem (Thecore::Generators::RepoFiles, shared with thecore:atom), never fetched. No
# .devcontainer/: the Workspace owns the devcontainer (thecore_devcontainer spec 2).
#   - CLAUDE.md: the slim one, what the app is, its commands and its peculiarities; the working rules
#     are the Workspace's.
#   - CI for the chosen forge, taking every job of the ATOM CI line, all blocking; .rubocop.yml and
#     .rubocop inherit the line's cops.
#   - .coverage-floor.yml: the floor of the line's host test job (thecore#55), required from the first
#     pipeline; `version`: the app's version, which the line's SBOM names.
#   - .gitignore: Rails' own (also with --skip-git), plus the alternative Gemfile pair of
#     `thecore-workspace link` and the line's local files.
# The repo's name is its folder's (a Workspace submodule's folder is its repo name), not Rails'
# underscored app_name.
repo_name = File.basename(destination_root)
# The line's cops want a documentation comment on every class Rails writes with a body (rubocop -A,
# below, fixes everything else), so the first pipeline's lint job is green.
{
  "app/controllers/application_controller.rb" => [/^class ApplicationController\b/, "# The base controller of the app.\n"],
  "app/helpers/application_helper.rb" => [/^module ApplicationHelper\b/, "# Helpers shared by every view.\n"],
  "app/mailers/application_mailer.rb" => [/^class ApplicationMailer\b/, "# The base mailer of the app.\n"],
  "app/models/application_record.rb" => [/^class ApplicationRecord\b/, "# The base model of the app.\n"],
  "config/application.rb" => [/^  class Application\b/, "  # The Rails application.\n"]
}.each do |file, (declaration, comment)|
  next unless File.exist?(File.join(destination_root, file))

  insert_into_file file, comment, before: declaration
end

# Rails' own CI (its GitHub workflow, Dependabot config, bin/ci and config/ci.rb) give way to the line's:
# one CI, the line's.
%w[.github/workflows/ci.yml .github/dependabot.yml bin/ci config/ci.rb].each { |file| remove_file file }
%w[.github/workflows .github].each do |dir|
  path = File.join(destination_root, dir)
  remove_dir dir if File.directory?(path) && Dir.empty?(path)
end
create_file "CLAUDE.md", repo_files.app_claude_md(app_name: repo_name, forge: forge, licence: licence), force: true
create_file "MIT-LICENSE", repo_files.mit_licence("the #{repo_name} authors"), skip: true if licence == "MIT"
repo_files.app_ci(app_name: repo_name, forge: forge, licence: licence).each do |path, content|
  create_file path, content, force: true
end
Thecore::Generators::LineRubocop.files(:app).each { |path, content| create_file path, content, force: true }
create_file ".coverage-floor.yml", repo_files.coverage_floor_yml(:app), force: true
create_file "version", "0.1.0\n", skip: true
# A new app has no tests of its own, so its first pipeline would measure no coverage: this smoke test
# boots the app (eager-loaded in CI) and asks its health check, so the floor has something to hold.
# Skipped when `rails new --skip-test` generated no test helper.
if File.exist?(File.join(destination_root, "test/test_helper.rb"))
  create_file "test/integration/health_check_test.rb", <<~RUBY, skip: true
    # frozen_string_literal: true

    require 'test_helper'

    # The app boots, with every Thecore engine, and answers its health check.
    class HealthCheckTest < ActionDispatch::IntegrationTest
      test 'the app boots and answers its health check' do
        get rails_health_check_path

        assert_response :success
      end
    end
  RUBY
end
# With --skip-git (the Workspace's tools make the repository themselves) Rails writes no .gitignore: its
# own one is written anyway, so an app has the same ignore list either way.
build(:gitignore) unless File.exist?(File.join(destination_root, ".gitignore"))
# Rails adds the master key to .gitignore only when the file exists as the key is written, never with
# --skip-git: the key that decrypts the credentials is never committed.
unless File.read(File.join(destination_root, ".gitignore")).match?(%r{^/config/master\.key$})
  append_to_file ".gitignore", "\n# Ignore master key for decrypting credentials and more.\n/config/master.key\n"
end
append_to_file ".gitignore", "\n#{repo_files.gitignore_block}"

# --- Standard installer chain ------------------------------------------------
# Needs the gems added above actually bundled and installable, i.e. real network
# access — genuinely optional (not a test-only escape hatch): a developer
# bootstrapping offline can say no here and run these steps by hand once they
# have connectivity. Wrapped in `after_bundle` (Rails' own template mechanism
# for "run this once the gems this template just added are actually bundled")
# so it runs after — never before — the gems above are installed.
# Rails 8's `rails new` only generates Propshaft (`--asset-pipeline=sprockets` is gone), but
# RailsAdmin 3 and the Thecore UI ATOMs run on Sprockets: swap the gem and
# write the manifest Sprockets requires at boot (the one `rails new` 7.2 generated). The
# layout's `stylesheet_link_tag :app` is Propshaft's "every stylesheet" name: Sprockets looks
# for an app.css that doesn't exist, so every page with the layout raised AssetNotFound.
if File.read(File.join(destination_root, "Gemfile")).match?(/^gem ["']propshaft["']/)
  gsub_file "Gemfile", /^gem ["']propshaft["'].*$/, 'gem "sprockets-rails"'
  layout = "app/views/layouts/application.html.erb"
  if File.exist?(File.join(destination_root, layout))
    gsub_file layout, /stylesheet_link_tag :app\b/, 'stylesheet_link_tag "application"'
  end
  create_file "app/assets/config/manifest.js", <<~JS, skip: true
    //= link_tree ../images
    //= link_directory ../stylesheets .css
    //= link_tree ../../javascript .js
    //= link_tree ../../../vendor/javascript .js
  JS
elsif options[:asset_pipeline].to_s != "sprockets"
  say_status :warning,
    "this template assumes --asset-pipeline=sprockets (got #{options[:asset_pipeline].inspect}) " \
    "-- rails_admin:install below is still configured for sprockets regardless, see the invocation " \
    "documented in this gem's README.",
    :yellow
end

after_bundle do
  run_thecore_installers if run_setup_now
  # Only once the app is bundled (Rails' own bundle, or the installer chain's).
  next if options[:skip_bundle] && !run_setup_now

  # The line's SBOM job reads the sha256 of every gem from the committed Gemfile.lock (its CHECKSUMS).
  abort("bundle lock --add-checksums failed -- aborting the app template") unless bundle_command("lock --add-checksums")
  # Rails' and the installers' files follow Rails' style, not the line's cops: autocorrected, so the
  # first pipeline's lint job is green. The line's base is read from this gem, never downloaded.
  next if Thecore::Generators::LineRubocop.autocorrect(:app) { |arguments| bundle_command("exec rubocop #{arguments}") }

  say_status :lint, "rubocop left offences: fix them before the first push (the ATOM CI line lints every push)", :yellow
end

# The standard installer chain, after the bundle (see above).
def run_thecore_installers
  # `bundle_command`/`rails_command` never abort on failure by themselves (verified
  # against railties' own source: `bundle_command` is a bare `system` call with no
  # result check at all; `rails_command` only aborts when `abort_on_failure: true` is
  # passed explicitly -- `generate` sets that internally, `rails_command` does not).
  # createApp.js's own equivalent was one `&&`-joined shell command that failed the
  # whole chain atomically on any step; matched here explicitly rather than silently
  # limping on into later steps against a broken bundle/app.
  abort("bundle install failed -- aborting the app template's installer chain") unless bundle_command("install")

  # `--orm=active_record`: this gem registers itself as the app's generator ORM (`:thecore`,
  # ADR 0002), and devise:install writes `require "devise/orm/<that ORM>"`, which doesn't exist.
  generate "devise:install", "--orm=active_record"

  # The `_namespace` positional argument ("app") is RailsAdmin::InstallGenerator's own
  # mount-path argument (not a placeholder/app-name) -- passing a non-blank value here
  # is what makes it skip its interactive "Where do you want to mount rails_admin?"
  # prompt (verified against its source), which nothing in this non-interactive chain
  # could ever answer. The resulting namespace is irrelevant: `thecore_ui_rails_admin`
  # already mounts `RailsAdmin::Engine` itself, in its own engine routes (see that
  # gem's `config/routes.rb`) -- a second, active mount in *this* app's routes.rb would
  # be a genuine duplicate route, not just cosmetic. `route(...)` below writes a
  # commented placeholder line containing the exact substring
  # (`"mount RailsAdmin::Engine"`) the installer checks for
  # (`routes.rb.include?('mount RailsAdmin::Engine')`) *before* calling it, so it skips
  # inserting an active one at all -- more robust than adding one and regex-stripping
  # it back out afterward (a future RailsAdmin release reformatting its generated line
  # would silently break a regex-based removal with no error raised anywhere).
  route "# mount RailsAdmin::Engine -- thecore_ui_rails_admin's engine routes already mount it"
  generate "rails_admin:install", "app", "--asset=sprockets"
  run_rails_and_thecore_installers
end

# The second half of the installer chain: Rails' own engines, then the Thecore runtime's.
def run_rails_and_thecore_installers
  rails_command "active_storage:install", abort_on_failure: true
  rails_command "action_text:install", abort_on_failure: true
  # action_text:install (above) may add its own `image_processing` Gemfile dependency
  # (verified against its source) -- this bundle is the one that actually picks that
  # up; devise:install/rails_admin:install above added nothing new to bundle beyond
  # what the first `bundle_command("install")` already covered, so no bundle call sits
  # between them.
  abort("bundle install failed -- aborting the app template's installer chain") unless bundle_command("install")
  rails_command "action_mailbox:install", abort_on_failure: true
  # No `cancan:ability`: app/models/ability.rb is written above, before anything boots.
  generate "erd:install"
  # The Thecore 3 runtime (ADR 0017 in thecore, #29): Solid Cable's config/cable.yml (the same
  # file the template already wrote) and Solid Queue's bin/jobs, the worker container's command,
  # plus the switch that keeps the one-shot import of an old installation's Redis jobs out of the
  # test environment. Their tables come from the engines' migrations (`bin/rails db:migrate`).
  generate "thecore_backend_commons:install"
  generate "thecore_background_jobs:install"
end
