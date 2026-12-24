## 3.25.0

- **`thecore:atom --forge=github`** for a RubyGems ATOM writes no secret in
  `.github/workflows/gempush.yml`: the ATOM CI line publishes through RubyGems trusted publishing.
  The `next_steps` status says what to register before the first release, with the exact values: a
  GitHub Actions pending trusted publisher (gem name, repository owner and name, workflow repository
  `gabrieletassoni/thecore`, workflow file `atom-ci.yml`, no environment) and the account's ID as the
  caller's `rubygems-owner` (GEN-086, thecore_devcontainer#108). A private `--gem-host` keeps its key.
- This gem's own caller passes no key: released through trusted publishing.

## 3.24.1

- **`thecore:atom --forge=github`** writes `id-token: write` next to `contents: write` in
  `.github/workflows/gempush.yml`, for RubyGems and a private gem server alike (GEN-046,
  thecore_devcontainer#105): the ATOM CI line's publish job will ask for it to publish through
  trusted publishing, and GitHub refuses the whole run of a caller that grants less. Nothing else
  changes yet: the caller still passes the key.
- This gem's own caller grants it too.

## 3.24.0

Content-only generators for the Thecore Workspace layout (#57, thecore_devcontainer#76): the App
template and `thecore:atom` write the content of a new repo, from this gem; the Workspace's tools
(`thecore-workspace add-app --new` / `add-atom --new`) make the repository, the forge project and the
links.

- **Nothing fetched**: the App template and `thecore:atom` no longer read thecore's `samples/`
  (`SampleFetcher` and `THECORE_SAMPLES_SOURCE` are gone): every file they write ships in this gem
  (`lib/generators/thecore/repo_files/`, `Thecore::Generators::RepoFiles`), so a gem version always writes the same repo, and generating needs no network: the autocorrect reads the line's rubocop
  base from the gem's copy (GEN-049, GEN-065, GEN-076).
- **App template**: no `.devcontainer/`, no `vendor/submodules`/`vendor/external`, no
  `.thecore-template-version`, no test-helper `DATABASE_URL` rewrite. It writes the slim `CLAUDE.md`,
  the Workspace's standard `config/database.yml` (GEN-078), Rails' `.gitignore` (also with
  `--skip-git`, and always `/config/master.key`) plus the alternative Gemfile pair
  (`/Gemfile.workspace*`) and the line's local files, the CI of the forge chosen with
  `THECORE_APP_TEMPLATE_FORGE` (`github` or `gitlab`, required non-interactively) taking every job of
  the ATOM CI line, all blocking (host tests with the coverage floor, lint, brakeman and bundler-audit,
  practices, pins, SBOM, licence gate; GEN-077), `.coverage-floor.yml`, `.rubocop.yml`/`.rubocop` on
  the line's cops, a `version` file, the app's licence (`THECORE_APP_TEMPLATE_LICENCE`, an SPDX id or
  expression or `proprietary`, required non-interactively and asked otherwise; `MIT` adds `MIT-LICENSE`) and a health check test. ATOMs are pinned `~> MAJOR.MINOR` (the line's pins
  job, thecore#54), rubocop and rubocop-rails at the line's versions, `image_processing ~> 2.3`
  (GHSA-jm85-wxjw-3vv5, GHSA-v99p-m5vm-fqqc). After the bundle: `bundle lock --add-checksums` and
  an offline `rubocop -A`. `sassc-rails`, which `rails_admin:install` appends again, is listed once, so
  Bundler no longer warns (GEN-080). Run it from the installed gem: `-m "$(dirname "$(gem which thecore_generators)")/templates/app_template.rb"`.
- **`thecore:atom` / `thecore-atom`**: the new `thecore-atom` executable creates the ATOM in `./NAME`
  outside any app (from a Rails app it refuses); no git repository, no host Gemfile entry. `--forge`
  (`github` or `gitlab`, required non-interactively) chooses the one CI caller written, now with the
  licence gate blocking and a `.coverage-floor.yml` (what a fresh ATOM measures, as an app's is what a fresh
  app measures); the Dummy app gets the standard `database.yml`
  instead of the `DATABASE_URL` rewrite in `boot.rb`; `CLAUDE.md` is the gem's slim one, which lints
  with the installed `rubocop` (it isn't in the ATOM's bundle, GEN-050); `--with`
  reads the host's versions from `--lockfile` (default `Gemfile.lock`); `rails plugin new` runs with
  `--skip-bundle`; the printed test commands ignore a `DATABASE_URL`, as the line does (GEN-036..GEN-053,
  GEN-075).
- **Workspace layout**: `--atom=NAME`, the cwd detection, the cross-boundary association hints and
  `thecore:check_practices` find ATOMs in the Workspace's `atoms/` next to `apps/` and `worktrees/`,
  never `vendor/submodules`; an ATOM's worktree under `worktrees/` is a target too, and check_practices from
  an app covers only the ATOMs its bundle uses (GEN-006..GEN-011, GEN-055, GEN-074, GEN-079).
- **Root, member and collection actions**: the generated file no longer has `visible? authorized?`, which
  Ruby evaluated while the app booted, before any request: with rails_admin 3.3 the app and every later
  `rails` command stopped with `undefined method '[]' for nil`. Being shown only to the users authorised
  for it is RailsAdmin's default; the commented example that narrows it is a `visible do` block and keeps
  the authorisation (GEN-081). In an action generated before, delete the line.
- **Association wiring**: the concern's module is `<Owner>Concern<Target>`, `MainAppConcernVehicle` in a
  host app and `VehicleRegistryConcernVehicle` in the ATOM `vehicle_registry`, instead of
  `ConcernVehicle` everywhere: an app and an ATOM, or two ATOMs, referencing the same model defined the
  same module twice, and the boot stopped with `ActiveSupport::Concern::MultipleIncludedBlocks`
  (GEN-082). A reference to a namespaced model no longer breaks the boot either.
  Nothing to migrate: an existing `concern_<target>.rb` keeps the module it defines, and new
  associations are added to it (GEN-083). Only if two of your existing files collide, rename the module by hand in all but
  one of them, in the file (`module ConcernVehicle` → `module VehicleRegistryConcernVehicle`) and in its
  registration (`Vehicle.include ConcernVehicle`, in the `model_concerns` initializer of
  `config/application.rb` or of the ATOM's engine, or in `after_initialize.rb`).
- **Fixtures**: `rails generate model Stop vehicle:references`, where no fixture of the app defines the
  vehicles `one` and `two` (typically `Vehicle` is an ATOM's), writes the stops' records commented out, naming
  the file they need first, instead of records whose missing reference made the app's whole suite fail with
  "Foreign key violations found in your fixture data" (GEN-085).
- **Generated Ruby files pass the line's rubocop as they are**, with no `rubocop -A`: the actions have no empty
  `else`, models and concerns are commented and nested, `after_initialize.rb` and `assets.rb` have the line's
  form (GEN-084). So do the files they edit: the `Engine` class of an ATOM has a comment (written by
  `thecore:atom`, or with the first registration in an older ATOM), and that registration leaves no empty line
  after `class Engine`. A re-run after `rubocop -A` no longer duplicates the `require` and precompile lines, and
  `check_practices` no longer reports such a `require` missing (GEN-030).
- **`thecore-atom --lockfile`** reads a lock with a PATH block (a gem used by path); it stopped with
  `Bundler::GemfileNotFound` (GEN-039).
- **App template**: `.gitignore` lists `/erd.*`, the diagram every `db:migrate` writes in development
  (GEN-066). In an existing app, add the line by hand.
- **README**: the hand-written `Api::ModelName` example closed `smart_merge`'s parenthesis too early, and
  raised an `ArgumentError`.

## 3.23.0

- **check_practices**: a class extended from `config.after_initialize` (`include`, `prepend`, `extend`,
  `class_eval`, also through `send`) is an error, `extension_in_after_initialize`, with its line: the
  block runs once, so the class loses the extension at the first development code reload.
  `ThecoreSettings::Setting`, never reloaded, is exempt (GEN-072, thecore ADR 0020). The check also
  runs alone with plain `ruby`, for the ATOM CI line (GEN-073).
- **Association wiring**: the inverse side is registered in a `<name>.model_concerns` initializer of
  `config/application.rb`, or of the ATOM's engine, after `thecore_backend_commons.default_modules`,
  instead of a `to_prepare` block of `config/initializers/after_initialize.rb`: from there the target
  loaded before every gem's default modules were registered, which could change its `json_attrs`.
  Registrations already in `after_initialize.rb` are not moved nor repeated (GEN-022, GEN-023).
- **App template**: samples from the `thecore` tag `samples-2026-12-23`, whose `CLAUDE.md` files teach
  the same rule.

## 3.22.0

- **Puma workers**: a new app's `config/puma.rb` says that in a Thecore image the backend's entrypoint
  sets `WEB_CONCURRENCY` from the container's limits, and keeps no `workers` line, so the environment
  always decides (GEN-071, #56, thecore_devcontainer ADR 0011). Existing host apps change nothing.
- **ATOM next steps**: `thecore:atom` prints `(cd test/dummy && RAILS_ENV=test bin/rails db:create)`,
  which creates the ATOM's test database also under the devcontainer's `DATABASE_URL`; the plain
  `db:create` made only the development one, so `rake test` failed with `NoDatabaseError` (#55).

## 3.21.0

Phase B of the ATOM test standard (thecore#43): every Behaviour inventory entry (GEN-001..GEN-070)
confirmed by the maintainer and covered by tests named after it; the disputed ones fixed (#32-#48,
coverage #49-#54).

- **Exit status**: every `thecore` generator exits 1 when a guard refuses to run (invalid name or
  `--atom`, failed `thecore:atom` guard), after printing why; before, 0 (#32).
- **Model hook**: `--with-api-concern`/`--with-admin-concern` includes land in namespaced models
  (#33); `--atom` takes only a plain ATOM name (no `/`, not starting with `.`), also in
  `check_practices` (#34).
- **Association wiring**: polymorphic references and references to a model found nowhere are not
  wired (a status line names the association to add by hand), so a generated migration never
  breaks the next boot (#35). New registrations go into a `config.to_prepare` block of
  `after_initialize.rb` (they survive development code reloads), at the file's own indentation;
  existing `after_initialize` registrations keep working (#36, ADR 0003 amended in `thecore`).
- **Action generators**: locale entries only under top-level keys that are locales; files that
  already hold the entry stay byte-identical, rewritten files are reported (`reformatted`), files
  without a locale or with YAML aliases/dates are skipped with a status line (#37, #38); starter JS
  uses `textContent` (#39); in an ATOM they stop (exit 1) unless the gemspec depends on
  `thecore_ui_rails_admin`, directly or through the host lockfile (#40); `--non-interactive` is
  declared as a no-op (#34).
- **`thecore:atom`**: works from a host with a standard `bin/rails` (absolute path to
  `rails plugin new`, licence line and `MIT-LICENSE` written by the generator) and reads
  `CLAUDE.md` before writing anything (#41); free text is written as given, `\0`/`\1` included
  (#42); `.gitignore` adds `/.env*` and `/test/dummy/config/*.key` (#43); the help says names are
  underscored.
- **check_practices**: `after_initialize.rb`/`assets.rb` required only in roots with actions,
  companion marker misses are warnings (#44), unreadable locale files are one
  `unreadable_locale_file` warning (#38), and the task exits 1 only when an error remains (#45).
- **App template**: samples come from the `thecore` tag pinned in the template
  (`THECORE_SAMPLES_REF = "samples-2026-12-13"`, never `master`), a trailing `/` on
  `THECORE_SAMPLES_SOURCE` is dropped (#46); the installer-chain variables are checked before any
  write (#47); `thecore_generators ~> 3.19` (#48).

## 3.20.0

- ATOM test standard (#31, thecore#43 Phase A): CI is only the thin caller of the ATOM CI line
  `atom-ci/v3` (lint, tests with a coverage floor, security, SBOM, blocking licence gate; push/PR,
  nightly and release), replacing the old test-and-publish workflow. rubocop inherits the line's
  base, with the offences of 2026-12-06 frozen in `.rubocop_todo.yml`.
- **Rails 7.2 dropped**: the gemspec requires `rails ">= 8.1", "< 8.2"` instead of `railties ">=
  7.2", "< 8.2"`. The Gemfile holds only `gemspec` plus the dev/test gems (`pg`, `minitest`,
  `minitest-reporters`, `rubocop`/`rubocop-rails` at the line's pins); `model_driven_api`,
  `thecore_ui_rails_admin` and the `RAILS_VERSION=7.2` switch are gone from it, and the Dummy app
  has no Devise, CanCanCan, `User` or `Ability` any more (thecore ADR 0014).
- Tests: `model_generator_default_concern_behavior_test.rb` deleted (it tested those two gems'
  default modules); opt-in seams S1/S2/S3 are defined only when their variable is set, so the
  default suite has no skips. `docs/BEHAVIOUR_INVENTORY.md` added (empty, with the Optional
  integrations classified). No change to the generators or their templates.

## 3.19.0

- ATOM generator: `thecore:atom` generates a minimal ATOM that follows the ATOM test standard
  (#30, ADR 0012 in `thecore`). Dependencies are opt-in: `--with=<atom,...>` or the prompt
  "Thecore ATOMs this ATOM depends on (comma separated, empty for none)"; each name must be
  resolved by the host's `Gemfile.lock` and goes in the gemspec as `~> X.Y` of that version. The
  gemspec otherwise depends only on `rails ">= 8.1", "< 8.2"`; `--skip-api-admin-deps` and the
  hard-coded `model_driven_api`/`thecore_ui_rails_admin` versions are removed. The `Gemfile` holds
  `gemspec` plus `pg`, `minitest`, `minitest-reporters`. The Dummy app's host pieces (`Ability`,
  Devise's ORM hook, ApplicationCable bases, a stand-in for the host's asset pipeline) and
  `abilities.rb` come only when the chosen ATOMs bring Devise or CanCanCan. CI is the thin
  callers of `atom-ci/v3` (push/PR, release, nightly; publish target only), replacing the copied
  test/publish jobs and the GitLab security-summary script. Lint files (`.rubocop.yml` on the
  line's base, `.rubocop`, `.gitignore` with `Gemfile.lock`), a `rake test` task, `rubocop -A` with
  the host's rubocop, an empty `docs/BEHAVIOUR_INVENTORY.md`, and the licence: MIT on RubyGems,
  `LicenseRef-Bancolini-Proprietary` on a private `--gem-host`. Tests run the generated ATOMs
  through the line's lint and test steps; this gem's Gemfile pins rubocop 1.93.0 / rubocop-rails
  2.38.0 for that.

## 3.18.0

- App template: new apps run on Solid Queue and Solid Cable in the app's own PostgreSQL, no
  Sidekiq and no Redis (#29, ADR 0017 in `thecore`), like every release/3 host. The `redis < 6`
  and `connection_pool ~> 2.4` pins are gone; the floors are `thecore_backend_commons ~> 3.16`
  (Solid Cable) and `thecore_background_jobs ~> 3.3` (Solid Queue, now with its own Gemfile line
  for the floor). The installer chain ends with `thecore_backend_commons:install` (Solid Cable
  `config/cable.yml`) and `thecore_background_jobs:install` (`bin/jobs`, and the first-boot Redis
  import off in `config/environments/test.rb`); the template also writes that same `cable.yml`
  itself, so a declined chain no longer leaves the Redis one `--skip-solid` writes. Production
  boots on `solid_queue` + `solid_cable` with one database. The tests compare `cable.yml` with the
  generator's template, check both floors, and (S1/S3) that no redis, redis-namespace or Sidekiq
  gem is in the lock and no generated file mentions Sidekiq or Redis. The test dummy's
  `cable.yml` is Solid Cable's too.

## 3.17.1

- ATOM generator: the generated `gempush.yml` can be rerun after a failed tag push (host
  private ticket 6259 in myapp-acme). The publish step skips `gem push` for a version the gem host already
  has, which would otherwise fail on "Repushing of gem versions is not allowed", and the tag and the
  release follow. RubyGems is asked through `api/v2/rubygems/<gem>/versions/<version>.json`; a
  `--gem-host` through `gem spec --remote` with the same key, falling back to the push if the key
  can't read. This gem's own `gempush.yml` does the same.

## 3.17.0

- App template: on-demand system tests (#28, ADR 0010 in `thecore`). It fetches
  `test/application_system_test_case.rb` and the smoke test `test/system/sign_in_test.rb` from
  `thecore`'s samples (an admin signs in through the Devise form, and an LDAP-only user signs in
  against the devcontainer's `ldap` service), plus `.devcontainer/ldap-users.ldif`, that service's
  test user. The samples' devcontainer runs a `selenium` browser (`SELENIUM_URL` on the app) and
  the `ldap` service; `bin/rails test:system` runs the tests, CI's `bin/rails test` skips them.
  Checked end to end on a generated app (real bundle, installers, both tests green).

## 3.16.0

- App template: new apps run on the Thecore 3 runtime, not Rails 8's defaults (#27, stage 1):
  no Solid Queue/Cache/Cable, Kamal or Thruster; Sidekiq (set by thecore_backend_commons),
  Action Cable on Redis and one production database, as the pilot. The template produces what
  `rails new --skip-solid --skip-kamal --skip-thruster` writes, without the `force_ssl`/
  `assume_ssl` that `--skip-kamal` turns on (the installation's proxy terminates SSL): it sets the
  three switches on the generator, so Rails skips `kamal init` and the `solid_*:install`
  commands, and removes the gems, the multi-database production config, the Solid Queue Puma
  plugin, `bin/thrust` and the Kamal lines of `.dockerignore`. The template tests check every
  file; S3 checks the lock and every file, and boots the app in production (Sidekiq, Redis cable,
  one database).

## 3.15.0

- **Rails 8.1** (private ticket 6091 in myapp-acme, ADR 0033 there): the gem accepts `railties >= 7.2,
  < 8.2` (was `~> 7.2`), so apps on Rails 8.1 can bundle it; its own suite and CI run on Rails
  8.1 (`RAILS_VERSION=7.2` runs them on 7.2.4 locally, best effort).
- App template: new apps start on Rails 8.1, `rails ~> 8.1.4, >= 8.1.4.1` (never 8.2), with
  floors `model_driven_api >= 3.13.2` (JSON with `include:` on 8.1) and `thecore_backend_commons
  ~> 3.11` (resolves on 8.1). Rails 8's `rails new` only does Propshaft: the template switches the
  app to Sprockets (`sprockets-rails` and `app/assets/config/manifest.js`), as RailsAdmin 3 and
  the pilot need, and writes `app/channels/application_cable/{connection,channel}.rb`, which
  Rails 8 no longer generates and `thecore_backend_commons` extends at boot; the layout's
  `stylesheet_link_tag :app` (Propshaft's name) becomes `"application"`, which Sprockets resolves. `redis < 6` stays as
  the pilot's line, with its reason updated. Rails 8's Solid Cache/Queue/Cable, Kamal and
  Thruster are left as `rails new` writes them (3.16.0 replaces them with the Thecore 3 runtime;
  the update path to them is #27).
- App template: the installer chain (`THECORE_APP_TEMPLATE_RUN_INSTALLERS=true` or a "yes") works
  again; with the current Thecore ATOMs it failed on Rails 7.2 too. The template writes
  `config/initializers/00_devise_orm.rb` (Devise's ActiveRecord hook, since the engines load
  `User` at boot) and the pilot's empty `app/models/ability.rb` before anything boots the app,
  `cancan:ability` is gone from the chain, and `devise:install` gets `--orm=active_record` (this
  gem is the app's generator ORM, so Devise wrote `require "devise/orm/thecore"`). New opt-in test
  S3 (`THECORE_REAL_INSTALL=1`) runs the chain for real: the app migrates, passes its own tests
  and eager-loads.
- `thecore:atom`: the generated gemspec requires `rails >= 7.2, < 8.2` (was `~> 7.2`) and
  `model_driven_api ~> 3.13, >= 3.13.2` (was `~> 3.9`; older ones fail on Rails 8.1); the dummy
  app gets `ApplicationCable::Connection`/`Channel` on Rails 8. The generated CI publishes only
  after a green test suite (#26), like the base ATOMs: `gempush.yml` ("Test and publish") has a
  `test` job on PostgreSQL 15 and a `publish` job with `needs: test` that pushes the gem, then
  tags it and attaches the JUnit report to the GitHub release; `.gitlab-ci.yml` has `test_gem`,
  and `build_gem` needs it and keeps the JUnit report. The ATOM gets
  `test/support/junit_report.rb` (required by its test helper) and `minitest-reporters`.

## 3.14.0

- The App template also fetches `.devcontainer/docker-socket-gid.sh` (made executable) and
  `.devcontainer/.gitignore` from `thecore`'s samples. The script, run last by `initializeCommand`
  on the host, writes the host's `docker.sock` group id to `.devcontainer/.env`, and the samples'
  `docker-compose.yml` adds it with `group_add`, so `docker` works as `vscode` without `sudo`; the
  `.gitignore` keeps that per-host `.env` out of git (ADR 0006 in `thecore_devcontainer`). The
  real-samples test (S1) now expects `initializeCommand` to end with the heal call followed by
  the gid call.

- `thecore:atom` with `--gem-host` other than RubyGems: the generated `gempush.yml` now pushes to
  that host (`gem push --host https://HOST *.gem`, key from the `GEMS_REPO_CREDENTIALS` repository
  secret) instead of RubyGems, which refused the gem since `allowed_push_host` names the other
  host. With the default host the workflow is unchanged.
- `thecore:atom`'s test-database rule in the dummy's `config/boot.rb` uses `URI`, like the App
  template: on a `DATABASE_URL` naming only the server (`postgres://u:p@db:5432`) the old regex
  replaced the host with the database name.

- `thecore:atom` publishes like the real ATOMs (thecore_devcontainer#14). The ATOM's repository
  starts on `release/3`, and the next steps push there. `gempush.yml` runs only on pushes to
  `release/3`. `.gitlab-ci.yml` builds the gem only when `lib/*/version.rb` changes (never on a
  tag), includes GitLab's SAST and Secret Detection templates, and adds a `security-summary` job
  running `script/security_summary.rb`, which the generator now fetches from `thecore`'s samples
  together with its test. New option `--gem-host=HOST` (default `rubygems.org`): the gemspec's
  `allowed_push_host` becomes `https://HOST`, and for a private server the GitLab CI pushes there
  (`GITLAB_GEM_REPO_TARGET`); with RubyGems the variable is left out, so `gem-compile.sh` falls
  back to RubyGems instead of pushing to `https:///`. The gemspec requires `rails ~> 7.2` (with
  `--skip-api-admin-deps` the ATOM used to resolve Rails 8.1), `changelog_uri` points at
  `release/3`, and the next steps give the ATOM's test sequence (`bin/rails db:create`, then
  `bin/rails test`). A new test runs on `thecore`'s real samples when `THECORE_REAL_SAMPLES_DIR`
  is set and runs the summary's test inside the generated ATOM. Needs the matching `thecore`
  master, which carries the updated `samples/ATOM_CLAUDE.md`.
- The App application template also fetches `samples/.github/workflows/security.yml`,
  `samples/script/security_summary.rb` and `samples/test/script/security_summary_test.rb`
  (thecore_devcontainer#9): a new app gets the pilot's security CI. On GitLab (`.gitlab-ci.yml`,
  already fetched): SAST, Secret Detection, brakeman, bundler-audit failing only on the nightly
  schedule, and a `security-summary` job running the script, all starting with the pipeline; the
  schedule never builds, tests, lints or deploys. On GitHub: brakeman and bundler-audit (nightly
  too) in their own workflow. The real-samples test (S1) asserts the jobs, the schedule
  exclusions, the fetched script, `CLAUDE.md`'s "Security scanning" section, and runs the
  script's test inside the generated app. Needs the matching `thecore` master, which carries the
  files.
- App template housekeeping (thecore_devcontainer#17). Security floors: `model_driven_api >=
  3.13.1`, `thecore_ui_rails_admin >= 3.8.7`, `thecore_backend_commons >= 3.10`,
  `thecore_auth_commons >= 3.6.3` (the last two get their own line only for the floor), and the
  `rails`/`puma` lines `rails new` writes become `>= 7.2.4`/`>= 7.2.1`. `redis < 6` and
  `connection_pool ~> 2.4` are pinned, each with its reason in a comment: both are still needed
  (a fresh resolve takes redis 6.0.0, which Action Cable 7.2 refuses, and can take Sidekiq 7.3.9
  with connection_pool 3). The "optional" gems block drops `thecore_auth_commons`,
  `thecore_settings`, `thecore_background_jobs` and `thecore_ui_commons`, which arrive as
  dependencies anyway (now named as such), and `thecore_connectors`, which isn't on RubyGems. The
  stale comments about samples not yet on `thecore` master and helper scripts not written by
  Setup Devcontainer are gone. The real-samples test (S1) asserts the floors on the Gemfile and on a
  real `bundle lock`. `thecore_backend_commons >= 3.10` (thecore_devcontainer#23): a new app gets
  3.10.0's job defaults (no job retries, failures set capped at 1, `THECORE_JOB_RETRIES` /
  `THECORE_FAILED_JOBS_KEPT`; thecore_devcontainer#16, #22) along with 3.9.1's ActionCable JWT
  verification.
- The App application template also fetches `samples/AGENTS.md` and
  `samples/docs/agents/{issue-tracker,triage-labels,domain}.md` (thecore_devcontainer#13): a new
  app's agents find the tracker (GitHub Issues or GitLab Issues, picked from the git remote), the
  five triage labels and the domain-docs layout without `/setup-matt-pocock-skills`, and agents
  other than Claude Code are pointed to `CLAUDE.md`. The real-samples test asserts them and
  `CLAUDE.md`'s required sections. Needs the matching `thecore` master, which carries the files.
- The App application template also fetches `samples/devcontainer/github-accounts.sh` and makes it
  executable. `postCreateCommand` runs it: it makes git use the right forwarded SSH key for each
  GitHub account's remotes, so a developer with several accounts can push to all of them. The
  App template's real-samples test (S1) asserts it, and that `initializeCommand` creates every
  active bind mount's host path (an existing `~/.claude.json` left untouched) before running the
  heal script. Needs the matching `thecore` master.
- `thecore:atom`: the new ATOM's dummy app runs on PostgreSQL (`rails plugin new
  --database=postgresql`, `database.yml` with the server from `PG*` and `<name>_<env>`
  databases), and its `config/boot.rb` forces `<name>_<RAILS_ENV>` whenever `DATABASE_URL` is set,
  so the tests never run against the host app's development database. `--skip-ci` drops the
  SQLite `ci.yml` and `dependabot.yml` Rails generated by itself: `gempush.yml` and
  `.gitlab-ci.yml` are the only CI. The next steps say `git submodule add -b release/3` and how
  to move from the `path:` Gemfile entry to the published gem (thecore_devcontainer#15).
- `thecore:atom`: a freshly generated ATOM passes its own tests on PostgreSQL with no manual edit
  (`bundle install`, `bin/rails db:create`, `bin/rails test`). With the API/Admin dependencies the
  dummy app gets an empty CanCan `Ability` and a Devise initializer, without which it failed at
  boot (`uninitialized constant Ability`, `undefined method devise for User`). With
  `--skip-api-admin-deps`, `config/initializers/abilities.rb` is no longer written (it included
  `CanCan::Ability`, which that bundle doesn't have). The ATOM's Gemfile pins
  `minitest ~> 5.25`. The end-to-end tests now run the generated ATOM's suite for both variants
  (thecore_devcontainer#21).
- The App application template also fetches `samples/devcontainer/heal-stale-containers.sh` and
  makes it executable. `devcontainer.json`'s `initializeCommand` runs it on the host before
  `docker compose up`: it removes the project's containers when the network they point at was
  deleted, which otherwise failed every devcontainer start with `network <id> not found`
  (ADR 0005 in thecore_devcontainer). Needs the matching `thecore` master, which carries the file.
- The App template removes the root `Dockerfile` and `bin/docker-entrypoint` that `rails new` 7.2
  generates. The Thecore build script (`app-compile.sh` in thecore_devcontainer) used a root
  `Dockerfile` whenever one existed, so the app was built with Rails' Kamal Dockerfile instead of
  the Thecore one, unlike the pilot (myapp-acme). Applies to the extension's "Create an App" and to
  a bare `rails new -m` alike; the real-samples test asserts it (thecore_devcontainer#7).
- The App template's end-to-end test also runs on a local checkout of `thecore`'s real samples
  when `THECORE_REAL_SAMPLES_DIR` names its `samples/` directory (skipped when unset), and asserts
  the generated app's heal, host-home and plugin-check scripts and `initializeCommand`
  (thecore_devcontainer#6). Test-only, no change to the generated app.

- The App template patches the generated `test/test_helper.rb` with the test-database rule: when
  `DATABASE_URL` is set, the test run uses `<app>_test` on the same server, so `rails test` in the
  devcontainer (whose `DATABASE_URL` names the development database) never touches development
  data. Unlike the pilot's regex, it also handles a URL naming only the server, which the CI
  samples use. The real-samples test also asserts both CI samples' test jobs: a Postgres
  service, `RAILS_ENV=test`, a server-only `DATABASE_URL`, and `db:test:prepare` before
  `rails test` (thecore_devcontainer#8). Needs the matching `thecore` master.

## 3.13.0

- The App application template now fetches `samples/.github/workflows/ci.yml` unconditionally,
  alongside the existing `.gitlab-ci.yml` fetch (thecore_generators#25, per ADR 0007 in the
  thecore repo) — same git-hosting-agnostic reasoning ADR 0006 already established for
  `thecore:atom`'s own dual-CI generation: no hosting-profile prompt, both files always written.
- See [thecore_generators#25](https://github.com/gabrieletassoni/thecore_generators/issues/25).

## 3.12.0

- Add a non-interactive/unattended mode for the App application template
  (thecore_generators#23, per ADR 0007 in the thecore repo): `THECORE_APP_TEMPLATE_NON_INTERACTIVE`
  (any non-blank value) bypasses the installer-chain `yes?` prompt; when set, the required
  `THECORE_APP_TEMPLATE_RUN_INSTALLERS` (`"true"`/`"false"`) decides whether the chain runs —
  the template aborts with a clear message if either is missing/invalid rather than guessing.
  Deliberately not auto-triggered by tty absence (unlike `thecore:atom`'s `TtyDetection`-based
  equivalent) — this template always runs as a real subprocess whose stdin is never a tty even in
  tests simulating interactive use, so tty-based auto-detection would misfire there.
- See [thecore_generators#23](https://github.com/gabrieletassoni/thecore_generators/issues/23).

## 3.11.0

- Extend `thecore:atom` (thecore_generators#22, per ADR 0006 in the thecore repo) to fetch
  `thecore`'s own `samples/ATOM_CLAUDE.md` and write it as the new ATOM's `CLAUDE.md`, via a new
  shared `Thecore::Generators::SampleFetcher` module using the same `THECORE_SAMPLES_SOURCE`
  env-var override mechanism the App template's own asset fetch already established
  (http(s)-vs-local-path branching, forced overwrite, fail-fast `abort` naming the
  file/source/underlying error). This completes `thecore:atom`'s scope as scoped by
  thecore_generators#19/#20/#22, matching the shape the App template already set for freshly
  generated apps.
- Like the App template's own fetch of `thecore/samples/CLAUDE.md` before it, this 404s against
  the real default GitHub URL until `thecore`'s `master` actually carries the commit that added
  `samples/ATOM_CLAUDE.md` (thecore#18) — as of this release that commit exists only in a local
  `thecore` checkout, not yet pushed to `origin/master`. Same operational sequencing note as the
  App template's own: push `thecore` before relying on the default in production, or point
  `THECORE_SAMPLES_SOURCE` at a local checkout in the meantime.
- See [thecore_generators#22](https://github.com/gabrieletassoni/thecore_generators/issues/22).

## 3.10.0

- Add `rails generate thecore:atom NAME` (`Thecore::Generators::AtomGenerator`,
  thecore_generators#20, per ADR 0006 in the thecore repo) — a Ruby port of
  `thecore_code_extension`'s `createATOM.js`, producing a complete, working ATOM
  end-to-end from a terminal: no VS Code, no extension required. Wraps `rails plugin
  new --full` and layers on the same Scaffold Files/CI/Gemfile conventions
  `createATOM.js` already produces, with several deliberate corrections along the
  way: `model_driven_api`/`thecore_ui_rails_admin` (now an interactive `yes?`,
  default yes, not unconditional) are added at this gem's own ADR 0001 version floor
  (`~> 3.9`/`~> 3.8`), not the stale `~> 3.1`/`~> 3.2`; the generated `gempush.yml`'s
  two long-standing bugs are fixed (a broken `awk` pipeline; `version_exists`
  referenced in `if:` conditions but never actually set, meaning the tag/publish
  steps have never run); the gemspec's own `rails` dependency is no longer silently
  dropped when the two Thecore dependencies are added (the JS original's blind
  line-replacement did exactly that); and the new ATOM directory is `git init`'d
  with one local commit, with remote creation/`git submodule add` left as a logged,
  human-run follow-up rather than automated. Both GitHub Actions and GitLab CI files
  are always generated unconditionally — no hosting-profile prompt — since which git
  host a developer pushes to is a per-developer choice this ecosystem already treats
  as generic, not something worth gating behind interactivity. `CLAUDE.md` fetching
  from the thecore repo's own `samples/` is a separate follow-up
  (thecore_generators#22).
- Takes no `--atom=NAME` option, unlike every other generator in this gem — creating
  a *new* ATOM only ever makes sense from a host app's own root, so it doesn't
  include `Thecore::Generators::AtomAware` at all.
- `--non-interactive` plus matching `--summary=`/`--description=`/`--author=`/
  `--email=`/`--url=`/`--skip-api-admin-deps` flags, consistent with every other
  generator in this gem — aborts immediately, listing exactly which required flags
  are missing, rather than silently defaulting to placeholder text.
- See [thecore_generators#20](https://github.com/gabrieletassoni/thecore_generators/issues/20).

## 3.9.0

- Add `rails generate thecore:collection_action NAME` (`Thecore::Generators::CollectionActionGenerator`,
  thecore_generators#21, per ADR 0006 in the thecore repo) — the third sibling to
  `thecore:root_action`/`thecore:member_action`, structurally identical (same `AtomAware`/
  `CompanionFiles`/`ActionCompanion` includes, same thin task-method sequence, `action_kind
  "collection_action"`), needing no changes to any of the three shared modules. No prior
  `addCollectionAction.js` ever existed to port — its own `templates/action.rb.tt` mirrors
  `thecore:root_action`'s simplicity (`add_action "<name>", :base, :collection`, a minimal
  GET/JSON example with an `ActivityLogChannel` broadcast) rather than the more complex,
  hand-written `save_filters.rb`/`load_filters.rb` pattern already living in
  `thecore_ui_rails_admin`.
- `rails thecore:check_practices`'s `ACTION_GENERATOR_CLASSES` now includes
  `CollectionActionGenerator`, so a missing Collection Action companion (view/JS/SCSS) is
  `fixable: true` and `--fix` regenerates it via the new generator's own template rendering —
  closing the gap ADR 0004 tracked as deliberate ("no generator to have gotten it right").
- See [thecore_generators#21](https://github.com/gabrieletassoni/thecore_generators/issues/21).

## 3.8.0

- Extend the App application template (thecore_generators#18, ADR 0005 in the thecore
  repo) to fetch and write devcontainer/CI/CLAUDE.md assets from `thecore`'s own
  `samples/` directory — `.devcontainer/*` (overwriting whatever the "Setup
  Devcontainer" bootstrap step created), `.gitlab-ci.yml`, and `CLAUDE.md`. The base
  location is one overridable point (`ENV["THECORE_SAMPLES_SOURCE"]`), defaulting to
  the real raw GitHub URL for `thecore`'s `samples/` on `master` (its actual default
  branch, not `release/3` as originally written in the ticket). This is what completes
  the App template: a freshly generated app now matches the best-practice reference
  end-to-end, not just a working Rails/Gemfile base.

## 3.7.0

- Add the App application template core (`lib/templates/app_template.rb`,
  thecore_generators#17, ADR 0005 in the thecore repo) — a genuine Rails application
  template (`rails new -m`, not a `thecore:*` generator), porting `createApp.js`'s
  Gemfile/vendor-directory behavior. Adds the standard Gemfile stack (devise,
  cancancan, rails_admin, sassc-rails, `model_driven_api` ~> 3.9, `thecore_ui_rails_admin`
  ~> 3.8 — both bumped to match this gem's own ADR 0001 `DefaultModuleRegistry` floor —
  plus `thecore_generators` itself as a `:development` dependency), a commented,
  discoverable-but-optional block for the rest of the generic Thecore ecosystem gems, and
  empty `vendor/submodules/`/`vendor/external/` placeholder directories (developer
  convenience only, not template content — see ADR 0005). The standard installer chain
  (devise/rails_admin/active_storage/action_text/action_mailbox/cancan/erd) is gated
  behind a genuine interactive `yes?` prompt, wrapped in `after_bundle` so it only runs
  once the gems above are actually bundled, and fails fast (mirroring `createApp.js`'s
  own atomic `&&`-chained shell command) rather than silently limping on if a step fails.
  Devcontainer/CI/CLAUDE.md asset generation, fetched from the `thecore` repo's own
  `samples/`, is a separate follow-up (thecore_generators#18).

## 3.6.0

- Extend `rails thecore:check_practices` with the Actions check
  (thecore_generators#14, per ADR 0004): scans `root_actions`, `member_actions`, and
  `collection_actions` under both ATOM (`lib/`) and host-app (`config/`) context, with the
  same generic rules for all three — `collection_actions` is scanned even though no generator
  creates files there yet (a hand-written one could already exist and go unaudited otherwise).
  Reports: missing/broken action-file markers, missing companion view/JS/SCSS (or a companion
  present but missing its own marker), a missing `after_initialize.rb` require line, and a
  missing locale entry checked against **every** `*.yml` already present in the locales
  directory, not just `en`/`it`.
- Add `--fix` (`rails thecore:check_practices -- --fix`, combinable with `--json`/`--atom=NAME`):
  applies every fixable violation from this category in one pass, no confirmation of its own.
  Companion-file fixes regenerate only the *specific* missing file by delegating straight to
  `RootActionGenerator`'s/`MemberActionGenerator`'s own template rendering (never the bundled
  "render all three companions" step, which could otherwise hit a non-interactive file-collision
  hang/prompt against a hand-customized sibling file that already exists) — `collection_action`
  companions are never fixable, since no generator exists to delegate to. Require-line and
  locale-entry fixes are generic (work for all three kinds, via a small internal
  `GenericFixTarget` built on `CompanionFiles`). A file/marker that already exists but lost its
  marker is never fixable (regenerating over it could clobber real customization — same
  principle as the Model check). After a `--fix` pass, the task re-scans and reports/exits
  based on whatever violations remain, per ADR 0004.
- Exit code / `--json` schema / `--atom` scoping are unchanged and now cover this category too.
- Fix two `--fix` correctness issues found during review: a host-app violation's fix could be
  silently misrouted into an unrelated ATOM when the check_practices process's own `Dir.pwd`
  happened to sit inside `vendor/submodules/<atom>/` at fix time (`AtomAware#atom_dir` falls
  back to cwd-based detection for an unset `--atom`, not host-app placement — the freshly-built
  fix-target generator's `destination_root` is now force-set to the exact `root` the violation
  was found under); and a companion file shared by two action kinds with the same action name
  (the companion rel_path is kind-agnostic) could trip Thor's interactive file-collision prompt
  on the second fix, since the target file the first fix just created was no longer missing —
  the companion fix now re-checks `File.exist?` immediately before rendering. Also extracted the
  `after_initialize.rb` require-line format into `ActionCompanion.require_line_for`, reused by
  both the real generators and the Actions check, so the two can no longer drift apart.
- See [thecore_generators#14](https://github.com/gabrieletassoni/thecore_generators/issues/14).

## 3.5.0

- Add `rails generate thecore:member_action NAME` (`Thecore::Generators::MemberActionGenerator`,
  thecore_generators#12) — the Member Action counterpart to `thecore:root_action`, reusing
  `Thecore::Generators::CompanionFiles` exactly as Root Action does. Its own `action.rb.tt` is
  a faithful port of `addMemberAction.js`'s server-side template — RailsAdmin `:member` action
  type, `http_methods [:get, :patch]`, XHR GET (JSON) + form PATCH (redirect) instead of Root's
  single fetch/JSON + `ActionCable.server.broadcast` action — not unified with Root's. Its
  `action.js.tt`/`action.html.erb.tt` still set up the same `ActivityLogChannel` ActionCable
  subscription Root's do; only the test button's click handler (XHR vs. `fetch`) and the added
  `form_with(..., method: :patch)` differ. Placement: `lib/member_actions/` in ATOM context,
  `config/member_actions/` in host-app context (same `--atom=NAME` mechanism as every other
  generator in this gem).
- Extract `Thecore::Generators::ActionCompanion`, the shared skeleton
  `RootActionGenerator`/`MemberActionGenerator` both build on (name validation, placement,
  and the thin task-method sequence every Thor generator needs defined directly on the class
  itself — see its own comment for why methods can't just live in a mixed-in module here).
  `RootActionGenerator` is refactored onto it too, with no behavior change (its existing test
  suite is unchanged and still passes).
- See [thecore_generators#12](https://github.com/gabrieletassoni/thecore_generators/issues/12).

## 3.4.0

- Add `rails thecore:check_practices` (thecore_generators#13), a Ruby port of
  `thecore_code_extension`'s `checkPractices.js` scoped to the Scaffold Files and Models
  checks (the Actions check and `--fix` land in thecore_generators#14):
  - **Scaffold Files** — validates `config/initializers/after_initialize.rb`/`assets.rb`
    exist and carry their structural marker, in **both** ATOM and host-app context (the JS
    original only ever ran this check in ATOM context).
  - **Models** — rescoped per ADR 0001: a model with no `Api::`/`RailsAdmin::` concern is the
    correct default and is never flagged; only an orphan `include` (pointing at a missing
    concern file) or a concern file present but missing a required marker is a violation.
  - Default output is human-readable text grouped by file; `--json` emits
    `{ "violations": [{ "file", "line", "message", "severity", "fixable", "code" }] }`.
    Scans the host app plus every ATOM under `vendor/submodules/` by default;
    `-- --atom=NAME` scopes to one. Exits non-zero whenever a violation is found.
  - CLI flags are passed after a literal `--` (the standard Rake convention for passing
    arguments through to a task), e.g. `rails thecore:check_practices -- --json --atom=foo`.
  - `ThecoreGenerators::Railtie` now also registers a `rake_tasks` block so the task is
    available automatically to any app depending on this gem.
- Add `Thecore::Generators::WorkspaceContext.all_atom_dirs(app_root)`, enumerating every valid
  ATOM directory under `vendor/submodules/` — used by `check_practices`'s default (no
  `--atom`) scan.
- See [thecore_generators#13](https://github.com/gabrieletassoni/thecore_generators/issues/13).

## 3.3.0

- Add `rails generate thecore:root_action NAME` (`Thecore::Generators::RootActionGenerator`),
  a Ruby port of `thecore_code_extension`'s `addRootAction.js`: produces the RailsAdmin root
  action file, its view/JS/SCSS companions, the `config/initializers/after_initialize.rb`
  require line, the `config/initializers/assets.rb` precompile line, and locale entries — from
  a terminal, with the same ATOM-aware placement (`Thecore::Generators::AtomAware`,
  `--atom=NAME`) the Model/Migration generators already use. In ATOM context the action file
  lands in `lib/root_actions/`; in host-app context it lands in `config/root_actions/` with a
  full-path `require` (Zeitwerk autoload safety — main-app actions are never on the load path).
  Discovered automatically via Rails' own namespace-by-path convention, no Railtie registration
  needed.
- Add `Thecore::Generators::CompanionFiles`, a reusable module (ensuring
  `after_initialize.rb`/`assets.rb` exist and carry the right require/precompile line
  idempotently, rendering the shared view/JS/SCSS companion trio, and writing RailsAdmin action
  locale entries) that the upcoming Member Action generator and `check_practices --fix` will
  build on too.
- Broadens the original JS's locale-entry behavior: the action's `admin.actions.<name>`
  entry is written into **every** `*.yml` file already present under `config/locales`, not
  just `en.yml`/`it.yml` — those two are only created as a fallback when the directory has no
  locale file yet.
- See [thecore_generators#11](https://github.com/gabrieletassoni/thecore_generators/issues/11).

## 3.2.0

- Migration-driven inverse-association wiring (ADR 0003 in the thecore repo):
  `Thecore::Generators::MigrationGenerator` and `ModelGenerator` now detect
  `references`/`add_reference` attributes on the migration being generated and
  write the missing inverse `has_many`/`has_one` side into the *target*
  model's canonical per-model concern — `config/initializers/concern_<target_model>.rb`
  (module `Concern<TargetModel>`) plus a `TargetModel.send(:include,
  ConcernTargetModel)` line registered in `config/initializers/after_initialize.rb`,
  following the cross-ATOM extension pattern `GUIDE.md §4.5` already documents.
- Interactively (a real TTY), prompts for the inverse association's
  cardinality via Thor's own `ask`/`limited_to:` (`has_many` default,
  `has_one`, or `skip`). Non-interactively — no TTY, or the new
  `--non-interactive` class option, for CI/scripted/extension invocations —
  defaults straight to `has_many` with no prompt.
- Idempotent: re-running the generator against the same target model does not
  duplicate an already-present association line or `after_initialize`
  registration; a second, later migration adding a *different* reference to
  the same target model appends into the same existing concern file.
- Cross-boundary case: when the target model lives in a different ATOM/app
  than the invoking one (resolved via a new `WorkspaceContext.model_root_for`
  helper), the concern and `after_initialize` registration are still written
  automatically into the *invoking* app/ATOM (never the target's own, per
  ADR 0003) — only the required gemspec/Gemfile dependency line is logged to
  the generator's own output; no dependency manifest is ever edited
  automatically.
- The generated concern file always carries a header comment identifying it
  as generator-maintained.
- See [thecore_generators#5](https://github.com/gabrieletassoni/thecore_generators/issues/5).`rails generate model Foo name:string` no longer generates `Api::ModelName`/
  `RailsAdmin::ModelName` concern files by default (ADR 0001 in the thecore repo) — the
  no-customization case now relies entirely on the default `json_attrs`/`navigation_label`/
  `navigation_icon` behavior that `model_driven_api`/`thecore_ui_rails_admin` `include` into
  every `ApplicationRecord` subclass automatically
  (`ThecoreBackendCommons::DefaultModuleRegistry`, gabrieletassoni/model_driven_api#5,
  gabrieletassoni/thecore_ui_rails_admin#7).
- Add `--with-api-concern`/`--with-admin-concern` class options to scaffold a starter
  concern file — identical in shape to what the generator produced before this release —
  for the case where customization is already known to be needed at generation time.
- Document adding a concern by hand after the fact in the README (the common case).
- `test/dummy` now boots real `model_driven_api`/`thecore_ui_rails_admin` (temporary
  git-based test dependencies, see the Gemfile) so
  `test/generators/thecore/model_generator_default_concern_behavior_test.rb` can prove,
  at runtime, that a model generated with no concern file still works — not just that no
  file was written.
- See [thecore_generators#4](https://github.com/gabrieletassoni/thecore_generators/issues/4).

## 3.1.0

- Register `config.app_generators.orm :thecore, migration: true, timestamps: true` in
  `ThecoreGenerators::Railtie`, so plain `rails generate model`/`rails generate migration`
  now resolve to `Thecore::Generators::ModelGenerator`/`MigrationGenerator` (namespaces
  `thecore:model`/`thecore:migration`) instead of ActiveRecord's own generators, with no
  new command vocabulary. Both wrap (not reimplement) `ActiveRecord::Generators::ModelGenerator`/
  `MigrationGenerator` — `rails generate active_record:model`/`active_record:migration`
  remain available directly as an escape hatch.
- Add `Thecore::Generators::WorkspaceContext`, a Ruby port of
  `thecore_code_extension`'s `workspaceContext.js` gemspec-presence-under-`vendor/submodules/`
  detection, reading `Dir.pwd` instead of a right-clicked VS Code folder. Both generators use
  it (via the shared `Thecore::Generators::AtomAware` module) to redirect model/migration
  placement into an ATOM's `app/models`/`db/migrate` when one is detected, with an explicit
  `--atom=NAME` class option as an override that works independent of `cwd`.
- `Api::ModelName`/`RailsAdmin::ModelName` concern files are generated and `include`d into
  the model exactly as `thecore_code_extension`'s `addModel.js` templates do today
  (unchanged by this release — see thecore_generators#3 / ADR 0001 in the thecore repo).
  `Endpoints::ModelName` is no longer generated by default (ADR 0001: add it by hand,
  following the `after_initialize` + `class_eval` pattern, only when a real custom action
  is needed).
- Test file generation is no longer suppressed — no more `--skip-test-framework`
  equivalent: `rails generate model Foo` now generates a real Minitest file, matching
  Rails' own `active_record:model` default, placed alongside the model (inside the ATOM,
  when one is detected).
- See [thecore_generators#3](https://github.com/gabrieletassoni/thecore_generators/issues/3).

## 3.0.0

- Bootstrap the gem: gemspec, Gemfile, Rakefile, `ThecoreGenerators::Railtie` (no-op), a
  `Rails::Generators::TestCase`-based test harness exercised against a placeholder
  generator, CI, and a tag-triggered RubyGems publish workflow. No generator behaviour
  yet — see [thecore_generators#2](https://github.com/gabrieletassoni/thecore_generators/issues/2).
