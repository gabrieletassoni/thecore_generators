# thecore_generators

Part of the [Thecore framework](https://github.com/gabrieletassoni/thecore/tree/release/3).

Rails-native generators for Thecore 3 apps and ATOMs — replacing the scaffolding logic
currently duplicated in the [Thecore VS Code extension](https://github.com/gabrieletassoni/thecore_code_extension).
Wherever Rails already has a native generator command to override (`rails generate
model`/`migration`), this gem hooks it instead of inventing new vocabulary; operations with
no Rails-native equivalent (ATOM creation, action scaffolding, app bootstrapping) get their
own `thecore:*`-namespaced generators or an application template. See
[`docs/adr/0002-thecore-generators-gem-and-generator-hook-mechanism.md`](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0002-thecore-generators-gem-and-generator-hook-mechanism.md)
in the thecore repo for the full design.

**Status:** Model + Migration generator hook (Phase 1 of
[ADR 0002](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0002-thecore-generators-gem-and-generator-hook-mechanism.md)),
plus default-concern removal ([ADR 0001](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0001-application-record-defaults-over-generated-concerns.md))
and migration-driven inverse-association wiring
([ADR 0003](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0003-migration-driven-inverse-association-wiring.md)).
`ThecoreGenerators::Railtie` registers `config.app_generators.orm :thecore, migration:
true, timestamps: true`, so plain `rails generate model`/`rails generate migration`
transparently apply thecore's scaffolding conventions — no new command vocabulary. **Phase 2
(check_practices + Root/Member Action generators) is complete** as of this release: `rails
generate thecore:root_action`, `rails generate thecore:member_action`, and `rails
thecore:check_practices` (Scaffold Files + Models + Actions, `--fix` included) all ship.
**The App application template** (`lib/templates/app_template.rb`, `rails new -m`) and
**`thecore:atom`** (also the `thecore-atom` executable) write the content of a new host app or ATOM
for the Thecore Workspace layout (`apps/`, `atoms/`, `worktrees/`): since 3.24.0 (#57) they fetch
nothing, everything they write ships in this gem, and the Workspace's `thecore-workspace add-app
--new` / `add-atom --new` make the repository, the forge project and the links. **The Collection
Action generator** (`rails generate thecore:collection_action`, thecore_generators#21) is also
complete. Design: ADR 0005 and
[ADR 0006](https://github.com/gabrieletassoni/thecore/blob/master/docs/adr/0006-atom-generator-dual-ci-manual-submodule-wiring-collection-action-reuses-existing-infra.md)
in the thecore repo, and the Thecore Workspace specs in thecore_devcontainer.

### What `rails generate model`/`rails generate migration` do now

- **Context-aware placement.** `Thecore::Generators::WorkspaceContext` detects whether
  the invoking process's `Dir.pwd` is inside a host app or an ATOM of its Thecore Workspace
  (`<workspace>/atoms/<atom>/`, next to `<workspace>/apps/<app>`, by gemspec presence — a Ruby port of `thecore_code_extension`'s `workspaceContext.js`).
  When an ATOM is detected, the model/migration/test files land inside that ATOM's own
  `app/models`/`db/migrate`/`test` instead of the host app's. Pass `--atom=NAME` (a folder of
  `atoms/`, or an ATOM's worktree under `worktrees/`) to override detection explicitly (works independent of `cwd`, e.g. from CI or the host-app
  root).
- **No concern files by default.** `Api::ModelName`/`RailsAdmin::ModelName` concern files
  are **not** generated (per
  [ADR 0001](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0001-application-record-defaults-over-generated-concerns.md)) —
  the no-customization case relies entirely on the default `json_attrs`/`navigation_label`/
  `navigation_icon` behavior that `model_driven_api` and `thecore_ui_rails_admin` `include`
  into every `ApplicationRecord` subclass automatically
  (`ThecoreBackendCommons::DefaultModuleRegistry`). Pass `--with-api-concern` and/or
  `--with-admin-concern` to scaffold a starter concern file, for the case where customization
  is already known to be needed at generation time:
  ```bash
  rails generate model Foo name:string --with-api-concern --with-admin-concern
  ```
  See "Adding a concern by hand" below for the (more common) case of realizing
  customization is needed *after* the model already exists.
- **No `Endpoints::ModelName` by default** (per ADR 0001) — add one by hand, following the
  `to_prepare` + `class_eval` pattern, only when a real custom action is needed.
- **Test file generation is never suppressed** — a real Minitest file is generated, same
  as Rails' own `active_record:model` default.
- **A fixture that can't load yet is commented out.** `model Stop vehicle:references`, where no fixture of
  the app defines the vehicles `one` and `two` (typically `Vehicle` is an ATOM's), writes the stops' records
  commented out, so the suite passes: write `test/fixtures/vehicles.yml`, then uncomment them.
- **Every generated Ruby file passes the ATOM CI line's rubocop as it is**, with no `rubocop -A`.
- **`rails generate active_record:model`/`active_record:migration` still work directly**
  as an escape hatch, entirely unaffected by the hook above.

Both `Thecore::Generators::ModelGenerator` and `MigrationGenerator` wrap (not reimplement)
`ActiveRecord::Generators::ModelGenerator`/`MigrationGenerator` — all attribute parsing and
template content is inherited; file placement, the two opt-in concerns, the line's form and the check on
the fixture are added on top.

### Adding a concern by hand

The common case is not knowing at `rails generate model` time that a model will need
custom API serialization or RailsAdmin configuration — that need usually surfaces later.
Since neither concern is generated by default, add the missing one directly instead of
regenerating the model:

**`Api::ModelName`** (custom `json_attrs`) — create `app/models/concerns/api/model_name.rb`:
```ruby
# frozen_string_literal: true

module Api
  # What the API shows of ModelName, and how.
  module ModelName
    extend ActiveSupport::Concern

    included do
      cattr_accessor :json_attrs
      self.json_attrs = ::ModelDrivenApi.smart_merge(json_attrs || {}, { only: %i[id name] })
    end
  end
end
```
then `include Api::ModelName` in the model. Because the default module (`model_driven_api`'s
`ModelDrivenApiDefaultJsonAttrs`) is already `include`d by the time the model class body
runs, `::ModelDrivenApi.smart_merge(json_attrs || {}, ...)` composes on top of it rather
than starting from nothing — the same pattern the opt-in `--with-api-concern` template
below uses.

**`RailsAdmin::ModelName`** (custom admin config) — create
`app/models/concerns/rails_admin/model_name.rb`:
```ruby
# frozen_string_literal: true

module RailsAdmin
  # How RailsAdmin shows ModelName.
  module ModelName
    extend ActiveSupport::Concern

    included do
      rails_admin do
        navigation_label I18n.t('admin.registries.label')
        navigation_icon 'fa fa-file' # see https://fontawesome.com/v5/search
        configure :some_field do
          hide
        end
      end
    end
  end
end
```
then `include RailsAdmin::ModelName` in the model. RailsAdmin evaluates same-origin
`rails_admin do ... end` blocks in registration order and later calls win on settings they
touch (`navigation_label`/`navigation_icon` are last-write-wins setters) — so this explicit
block, `include`d after the default from the class body, overrides the default's
`navigation_label`/`navigation_icon` while the default itself keeps applying to every other
model that has no concern of its own.

Either concern can be added independently — a model doesn't need both just because it
needs one.

### Inverse association wiring for `references` columns

Rails' own generators only ever wire the owning (`belongs_to`) side of a `references`/
`add_reference` column — the inverse `has_many`/`has_one` side has always been a manual
follow-up. `rails generate model`/`migration` now write that missing inverse side
automatically into the *target* model's own canonical concern
(`config/initializers/concern_<target_model>.rb`, included from the `model_concerns`
initializer of `config/application.rb` or of the ATOM's engine, so it survives development code reloads):

```bash
rails generate migration AddPostRefToComments post:references
# → prompts: "Inverse association on Post for this reference (has_many/has_one/skip)?"
# → writes `has_many :comments` into config/initializers/concern_post.rb
```

The concern's module is named `<Owner>Concern<Target>`: `MainAppConcernPost` in a host app, whatever
its name, `VehicleRegistryConcernPost` in the ATOM `vehicle_registry`, so an app and its ATOMs can each
add associations to the same model. An existing concern file keeps the module it defines.

With a real terminal attached you're prompted for cardinality (`has_many` default, `has_one`,
or `skip`); pass `--non-interactive` (always used by `addModel`/`addMigration` in the VS Code
extension, and recommended for any other scripted/CI invocation) to skip the prompt and default
straight to `has_many`. Re-running the generator against the same target model never duplicates
an already-written association line, and a later, different reference onto the same target
appends into the same existing concern file. When the target model lives in a different ATOM
than the one being generated into, the concern is still written into the *invoking* app/ATOM
(never the target's own) and the generator logs — but never edits — the gemspec/Gemfile
dependency line a human needs to add so that include actually resolves. Nothing is wired for a
polymorphic reference (write the inverse by hand on each owner) or for a target model that doesn't
exist yet: a status line names the association to add later, so the next boot can't fail. Full
mechanics in `docs/agents/model-and-migration-generators.md`.

### `rails generate thecore:root_action NAME`

A Ruby port of `thecore_code_extension`'s `addRootAction.js` — produces the same end result
from a terminal, with the same ATOM-aware placement `rails generate model`/`migration` use:

```bash
rails generate thecore:root_action my_action
```

This creates:

- The RailsAdmin action config file — `lib/root_actions/my_action.rb` in ATOM context,
  `config/root_actions/my_action.rb` in host-app context (main-app actions never live under
  `lib/`, for Zeitwerk autoload safety).
- Its view/JS/SCSS companions: `app/views/rails_admin/main/my_action.html.erb`,
  `app/assets/javascripts/rails_admin/actions/my_action.js`,
  `app/assets/stylesheets/rails_admin/actions/my_action.scss`.
- A `require` line inserted into `config/initializers/after_initialize.rb` (created from a
  skeleton if absent) — `require 'root_actions/my_action'` in ATOM context, a full
  `Rails.root.join(...)` require in host-app context (`config/` isn't on the load path).
- A precompile line inserted into `config/initializers/assets.rb` (created from a skeleton if
  absent).
- An `admin.actions.my_action` locale entry (`menu`/`title`/`breadcrumb`, all set to the
  title-cased action name) written into **every** `*.yml` file already present under
  `config/locales`, under each of its locale keys (`en`, `it`, `pt-BR`, …) —
  `en.yml`/`it.yml` are created first only when the directory has none yet. Files that already
  hold the entry are left byte-identical; files with no locale key or that aren't plain YAML
  (aliases, dates) are skipped with a status line; a rewritten file loses its comments and
  quoting, and the output says so.

`NAME` must be snake_case (lowercase letters, digits, underscores). `--atom=NAME` overrides
placement the same way it does for `rails generate model`/`migration`. In an ATOM, its gemspec must
depend on `thecore_ui_rails_admin` (directly or through another ATOM): otherwise the generator
stops before writing anything. Re-running the
generator against the same action name never duplicates the require line, the precompile
line, or a locale entry.

The reusable pieces behind this (`Thecore::Generators::CompanionFiles`,
`Thecore::Generators::ActionCompanion`) are shared with `thecore:member_action` (below), and
`check_practices --fix` (further below) delegates straight to both generators' own template
rendering rather than reimplementing it.

### `rails generate thecore:member_action NAME`

The Member Action counterpart to `thecore:root_action` above — a Ruby port of
`thecore_code_extension`'s `addMemberAction.js`, sharing everything about placement, the
after_initialize.rb/assets.rb/locale mechanics, and even the generator implementation itself
(`Thecore::Generators::ActionCompanion`) with Root Action:

```bash
rails generate thecore:member_action my_action
```

Same file layout as Root Action (`lib/member_actions/`/`config/member_actions/`,
`app/views/rails_admin/main/my_action.html.erb`, `.../actions/my_action.js`/`.scss`,
after_initialize.rb require line, assets.rb precompile line, every-locale-file entry,
`--atom=NAME`, idempotent re-run). What differs is each action's own template content — not
unified between the two, matching `addRootAction.js`/`addMemberAction.js`'s own separate
templates exactly:

- **`action.rb`** (server-side, the real behavioral difference) — a RailsAdmin `:member`
  action (`http_methods [:get, :patch]`) whose controller branches on `request.xhr? &&
  request.get?` (returns JSON) vs. `request.patch?` (a form submission, redirects back to the
  record), instead of Root's single `:root` action with a fetch/JSON + `ActionCable.server.broadcast`
  example.
- **`action.js`/`action.html.erb`** — both still set up the same `ActivityLogChannel`
  ActionCable subscription Root's do; only the test button's click handler differs (a plain
  XHR `GET` here vs. `fetch` there), and the view adds a `form_with(..., method: :patch)` for
  the PATCH half of the example.

### `thecore-atom NAME` (`thecore:atom`)

```bash
cd <workspace>/atoms
thecore-atom tcp_debugger --forge=github                  # asks the rest
thecore-atom tcp_debugger --non-interactive --summary="TCP Debugger" --description="Debugs TCP" \
  --author="Jane Doe" --email=jane@example.com --url=https://github.com/OWNER/tcp_debugger --forge=gitlab \
  [--gem-host=gems.example.com] [--with=thecore_backend_commons --lockfile=../apps/my_app/Gemfile.lock]
```

Creates a complete ATOM in `./NAME` (underscored, as Rails does: `my-atom` becomes `./my_atom` and
the gem `my_atom`), outside any Rails app: `rails generate` needs an app, so the gem ships the
`thecore-atom` executable, which runs the `thecore:atom` generator with the current directory as
destination root; from a Rails app's root the generator refuses. Content only: no git repository,
no forge project, no host Gemfile entry (`thecore-workspace add-atom --new` does those). It writes:

- a Rails engine (`rails plugin new --full --database=postgresql --skip-bundle`), whose gemspec
  depends on Rails (`>= 8.1, < 8.2`) and on each `--with` ATOM at `~> X.Y` of the version the
  `--lockfile` (a host app's `Gemfile.lock`) resolves; MIT on RubyGems, a first-party proprietary
  licence with `--gem-host`;
- the Dummy app on the Workspace's standard `database.yml` (`<atom>_dev`/`<atom>_test`, server from
  `PG*`), with the host pieces Devise and CanCanCan need when the dependencies bring them;
- the CI caller of the ATOM CI line `atom-ci/v3` for the `--forge` (`.github/workflows/gempush.yml`
  or `.gitlab-ci.yml`), licence gate blocking, publishing to RubyGems or `--gem-host`, and
  `.coverage-floor.yml`; `.rubocop.yml` on the line's cops, `.gitignore`, the empty Behaviour
  inventory, the JUnit report, the slim `CLAUDE.md`;
- then `rubocop -A` (from the bundle or the installed gems, on this gem's copy of the line's cops) so the first push is lint-clean.

Its own tests, as the line runs them: `cd NAME && bundle install && (cd test/dummy && env -u
DATABASE_URL RAILS_ENV=test bin/rails db:create) && env -u DATABASE_URL bundle exec rake test`. Details: `docs/agents/atom-generator.md`.

### `rails generate thecore:collection_action NAME`

The third sibling to `thecore:root_action`/`thecore:member_action` — structurally identical
(same shared `AtomAware`/`CompanionFiles`/`ActionCompanion` modules, same file layout, same
`--atom=NAME`/idempotent-re-run behavior). Unlike Root/Member, there's no
`addCollectionAction.js` this ports — `checkPractices.js` audited `collection_actions` but
nothing ever generated them, so this is new, not a port:

```bash
rails generate thecore:collection_action my_action
```

Its own `templates/action.rb.tt` mirrors Root Action's simplicity — `add_action 'my_action',
:base, :collection do ... end`, a minimal GET/JSON example with an `ActivityLogChannel`
broadcast — rather than the more complex, hand-written `save_filters.rb`/`load_filters.rb`
pattern already living in `thecore_ui_rails_admin`: a generator's starter template exists to be
customized from a simple base, not to demonstrate every RailsAdmin `:collection` feature. A
collection action operates against a model's whole index (all records), as distinct from a
member action (one record) or a root action (global, no model scope at all).

### `rails thecore:check_practices`

A Ruby port of `thecore_code_extension`'s `checkPractices.js` — audits **Scaffold Files**
(thecore_generators#13), **Models** (thecore_generators#13), **Reloadable classes** (thecore ADR 0020)
and **Actions** (thecore_generators#14, `--fix` included).

```bash
rails thecore:check_practices                       # host app + the ATOMs of its Workspace's atoms/ it bundles
rails thecore:check_practices -- --atom=my_atom      # scope to a single ATOM (or ATOM worktree), bundled or not
rails thecore:check_practices -- --json              # structured output for CI/the VS Code extension
rails thecore:check_practices -- --fix               # apply every fixable violation, no confirmation
```

The `--` before any flag is the standard Rake convention for passing arguments through to a
task instead of having Rake's own option parser reject them — see
[Rake's own docs](https://ruby.github.io/rake/doc/rakefile_rdoc.html#label-Task+Arguments).
Flags combine freely, e.g. `rails thecore:check_practices -- --atom=my_atom --fix --json`.

- **Scaffold Files** — in a root (host app or ATOM) with at least one action,
  `config/initializers/after_initialize.rb` and `assets.rb` must exist and carry their
  structural marker (`Rails.application.configure do` / `Rails.application.config.assets.precompile`).
  A root without actions needs neither. Not fixable.
- **Models** — rescoped per [ADR 0001](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0001-application-record-defaults-over-generated-concerns.md):
  a model with **no** `Api::`/`RailsAdmin::` concern is the correct, no-customization default
  and is never flagged. Only two states are violations: a model `include`-ing a concern module
  whose file doesn't exist (`orphan_api_include`/`orphan_rails_admin_include`), or a concern
  file present but missing one of its required markers (`extend ActiveSupport::Concern` plus
  `cattr_accessor :json_attrs` for `Api::`, `rails_admin do` for `RailsAdmin::`). Not fixable —
  regenerating over an existing, hand-edited concern could clobber real customization.
- **Reloadable classes** — a class extended (`include`, `prepend`, `class_eval` and the like) in a
  `config.after_initialize` block is an error: the block runs once, so a development code reload
  loses the change. Move it to `to_prepare`. Not fixable. The ATOM CI line runs this check alone.
- **Actions** — scans `root_actions`, `member_actions`, and `collection_actions` (in `lib/` for
  an ATOM, `config/` for the host app), with the same rules for all three. Reports
  missing/broken action-file markers (`RailsAdmin::Config::Actions.add_action`, `http_methods`
  — never fixable), a missing companion view/JS/SCSS or one present but missing its own marker
  (a *missing* companion is an error, fixable for all three kinds — `root_action`/`member_action`/
  `collection_action` — by delegating straight to that kind's own generator's template
  rendering; an *existing* companion missing a marker is a warning, never fixable, same reasoning as
  Models), a missing `after_initialize.rb` require line (fixable, all three kinds), and a
  missing locale entry checked against **every** `*.yml` already present in the locales
  directory, under each of its locales (a warning, fixable, all three kinds). A locale file
  that isn't plain YAML (aliases, dates) is one `unreadable_locale_file` warning.

Default output is human-readable text grouped by file; `--json` emits
`{ "violations": [{ "file", "line", "message", "severity", "fixable", "code" }] }` — `code` is
a stable identifier (e.g. `missing_after_initialize`, `orphan_api_include`,
`missing_companion_view`) a future consumer can filter on without depending on `message` text.
`--fix` applies every fixable violation in one pass with no confirmation of its own — whoever
passes it has already decided — then re-scans and reports/exits based on whatever violations
remain (so a violation this run can't fix, e.g. an action file's own broken
`RailsAdmin::Config::Actions.add_action` marker, still shows up after `--fix`). The task exits
non-zero whenever an **error** remains, zero otherwise (warnings alone exit zero), so it's usable as a CI gate either
with or without `--fix`.

### Application Template (`rails new -m`)

```bash
THECORE_APP_TEMPLATE_NON_INTERACTIVE=1 THECORE_APP_TEMPLATE_RUN_INSTALLERS=true \
THECORE_APP_TEMPLATE_FORGE=github THECORE_APP_TEMPLATE_LICENCE=MIT \
  rails new apps/my-app --database=postgresql --skip-git \
  -m "$(dirname "$(gem which thecore_generators)")/templates/app_template.rb"
```

A Rails application template, run from the installed gem (`thecore-workspace add-app --new` does,
with the version the dev image pins), never from a URL. It writes the Thecore 3 host app: the Gemfile
stack (ATOMs pinned `~> MAJOR.MINOR`, rubocop at the ATOM CI line's versions), the Thecore 3 runtime
(Solid Queue, Solid Cable, no Kamal/Thruster/Redis, the Thecore Dockerfile), the Workspace's standard
`config/database.yml`, the slim `CLAUDE.md`, the CI of the chosen forge taking every job of the ATOM
CI line (tests with the coverage floor, lint, brakeman and bundler-audit, practices, pins, SBOM,
licence gate), `.coverage-floor.yml`, `.rubocop.yml`, `version`, the app's licence, a health check
test and `.gitignore` (Rails' own plus the Workspace's alternative Gemfile pair and rails-erd's diagram). No devcontainer, no
`vendor/submodules`: the Workspace owns them. With installers on it runs the standard installer chain
after the bundle, then `bundle lock --add-checksums` and `rubocop -A`, so the first pipeline is green.

Switches: `THECORE_APP_TEMPLATE_NON_INTERACTIVE` (any value), `THECORE_APP_TEMPLATE_RUN_INSTALLERS`
(`true`/`false`), `THECORE_APP_TEMPLATE_FORGE` (`github`/`gitlab`) and `THECORE_APP_TEMPLATE_LICENCE` (an
SPDX id or expression, or `proprietary`), all three required non-interactively and asked otherwise. Details:
`docs/agents/app-template.md`.

## Installation

Add to your host app's or ATOM's `Gemfile`:

```ruby
gem "thecore_generators", "~> 3.0"
```

## Running tests locally

Tests use a `Rails::Generators::TestCase`-based harness against the `test/dummy` Rails
app included in this repo (needed to exercise generators the way a real host app would). It
bundles only this gem: the Gemfile holds `gemspec` plus the dev/test gems, every runtime
dependency (Rails `>= 8.1, < 8.2` included) is in the gemspec, and `Gemfile.lock` is never
committed (the ATOM test standard, thecore ADRs 0011–0014).

`test/dummy` runs on PostgreSQL only (never SQLite). Create its test database once, then run
the suite:

```bash
bundle install
(cd test/dummy && RAILS_ENV=test bin/rails db:create)
bundle exec rake test
```

Connection settings come from `PGHOST`/`PGPORT`/`PGUSER`/`PGPASSWORD` (defaults
`db`/`5432`/`postgres`/`postgres`). If `DATABASE_URL` is set to a PostgreSQL URL (e.g. inside the
Thecore devcontainer), `test/dummy/config/boot.rb` keeps its server/credentials but always
swaps the database name to `thecore_generators_<RAILS_ENV>`, so tests never touch the host
app's database — no need to unset it.

`bundle exec rake` alone runs the same suite (`test` is the default Rake task).

To run a single test file:

```bash
bundle exec ruby -Itest test/generators/thecore/model_generator_test.rb
```

## Who depends on this

The host backend app's own `Gemfile` (`:development` group) and the
[Thecore VS Code extension](https://github.com/gabrieletassoni/thecore_code_extension)'s
`addModel`/`addMigration` commands both depend on this gem being present to get Thecore-aware
`rails generate` behavior — the extension actually checks for it and offers to add it
automatically if it's missing, since without it `rails generate model`/`migration` still "work"
but silently skip every convention described above. See `docs/agents/consumers.md`
for detail.

## Releasing

Version lives in `lib/thecore_generators/version.rb`. CI is the ATOM CI line `atom-ci/v3`
(`.github/workflows/gempush.yml` is only its thin caller): lint, tests, security, SBOM and the
licence gate at every push, pull request and nightly; pushing a version bump to `release/3`
publishes it to RubyGems only when every job is green, then tags it and creates the GitHub
release with the SBOM and the JUnit report attached.

## License

MIT — see [`MIT-LICENSE`](MIT-LICENSE).
