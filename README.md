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
**Phase 3's App application template** (porting `createApp.js`) is complete as of this release —
both the core (`lib/templates/app_template.rb`: Rails app + Gemfile stack + vendor placeholders,
thecore_generators#17) and devcontainer/CI/CLAUDE.md asset fetching from the thecore repo's own
samples (thecore_generators#18) have shipped. See
[ADR 0005](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0005-app-template-scoped-to-rails-new-m-assets-sourced-from-thecore-samples.md)
in the thecore repo for the full design. **The Collection Action generator** (`rails generate
thecore:collection_action`, thecore_generators#21) is also complete as of this release — see
[ADR 0006](https://github.com/gabrieletassoni/thecore/blob/master/docs/adr/0006-atom-generator-dual-ci-manual-submodule-wiring-collection-action-reuses-existing-infra.md)
in the thecore repo (`master`, thecore's actual default branch — unlike this gem's own
`release/3`; the ADR 0001-0005 links above predate that distinction being double-checked).
**`thecore:atom`** (`rails generate thecore:atom NAME`, thecore_generators#20/#22) is
feature-complete, including its `CLAUDE.md` fetch from thecore's own `samples/ATOM_CLAUDE.md`.
Both generators are documented in the thecore repo's `docs/GUIDE.md` (§4.2.1, §4.2.2, §4.8) and
`docs/WALKTHROUGH.md`.

`thecore:atom` reads its `CLAUDE.md` from `thecore`'s `master`; the App template fetches its
samples from the `thecore` tag it pins (`THECORE_SAMPLES_REF`), so a sample this gem starts
fetching must be in that tag (or on `master`, for `thecore:atom`) before the release that fetches
it (until then the fetch 404s and the generator aborts with a message naming the file). See the
Unreleased entries in `CHANGELOG.md` for the samples the next release needs.

### What `rails generate model`/`rails generate migration` do now

- **Context-aware placement.** `Thecore::Generators::WorkspaceContext` detects whether
  the invoking process's `Dir.pwd` is inside a host app or an ATOM (`vendor/submodules/<atom>/`,
  by gemspec presence — a Ruby port of `thecore_code_extension`'s `workspaceContext.js`).
  When an ATOM is detected, the model/migration/test files land inside that ATOM's own
  `app/models`/`db/migrate`/`test` instead of the host app's. Pass `--atom=NAME` to
  override detection explicitly (works independent of `cwd`, e.g. from CI or the host-app
  root).
- **No concern files by default.** `Api::ModelName`/`RailsAdmin::ModelName` concern files
  are **not** generated (per
  [ADR 0001](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0001-application-record-defaults-over-generated-concerns.md)) —
  the no-customization case relies entirely on the default `json_attrs`/`navigation_label`/
  `navigation_icon` behavior that `model_driven_api` and `thecore_ui_rails_admin` `include`
  into every `ApplicationRecord` subclass automatically
  (`ThecoreBackendCommons::DefaultModuleRegistry`). Pass `--with-api-concern` and/or
  `--with-admin-concern` to scaffold a starter concern file — identical in shape to what
  this generator produced before this default changed — for the case where customization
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
- **`rails generate active_record:model`/`active_record:migration` still work directly**
  as an escape hatch, entirely unaffected by the hook above.

Both `Thecore::Generators::ModelGenerator` and `MigrationGenerator` wrap (not reimplement)
`ActiveRecord::Generators::ModelGenerator`/`MigrationGenerator` — all attribute parsing and
template content is inherited as-is; only file placement and the two opt-in concerns are
added on top.

### Adding a concern by hand

The common case is not knowing at `rails generate model` time that a model will need
custom API serialization or RailsAdmin configuration — that need usually surfaces later.
Since neither concern is generated by default, add the missing one directly instead of
regenerating the model:

**`Api::ModelName`** (custom `json_attrs`) — create `app/models/concerns/api/model_name.rb`:
```ruby
module Api::ModelName
  extend ActiveSupport::Concern

  included do
    cattr_accessor :json_attrs
    self.json_attrs = ::ModelDrivenApi.smart_merge(json_attrs || {}), { only: [:id, :name] }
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
module RailsAdmin::ModelName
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

### `rails generate thecore:atom NAME`

Produces a minimal ATOM (a Rails engine, the Thecore unit of modular functionality) that follows
the **ATOM test standard** from its first commit (ADR 0012 in `thecore`): it depends only on what
you ask for, and its CI is the shared ATOM CI line `atom-ci/v3`. From a terminal, no VS Code
required:

```bash
rails generate thecore:atom tcp_debugger --with=thecore_backend_commons
```

Unlike every other generator in this gem, `thecore:atom` takes **no `--atom=NAME` option** —
creating a *new* ATOM only ever makes sense from a host app's own root, so it doesn't include
`Thecore::Generators::AtomAware` at all. It fails fast with a clear error if `vendor/submodules/`
doesn't exist yet in the current app, if `NAME` isn't a valid gem name (lowercase letters,
digits, underscores, hyphens, starting with a letter; it is underscored, as Rails does:
`my-atom` becomes `vendor/submodules/my_atom` and the gem `my_atom`), or if
`vendor/submodules/<NAME>` already exists — the last one matters because `rails plugin new`'s own `-f` (force) flag would otherwise
silently overwrite an existing ATOM with the same name.

It prompts (interactively, or via `--summary=`/`--description=`/`--author=`/`--email=`/`--url=`
with `--non-interactive`) for the same five fields `createATOM.js` always had, then:

- **Dependencies are opt-in.** `--with=<atom,...>` (comma separated; given, it skips the prompt), or interactively the prompt
  "Thecore ATOMs this ATOM depends on (comma separated, empty for none)", asked again until every
  name resolves. Each name must be resolved by the host app's `Gemfile.lock` (a name it doesn't
  resolve, or a missing lockfile, stops the generator before it writes anything) and is declared
  in the gemspec as `~> X.Y` of that version, with its `require` in `lib/<name>.rb`. With none the
  gemspec depends only on `rails ">= 8.1", "< 8.2"`, the Rails line of `atom-ci/v3`. There is no
  `--skip-api-admin-deps` and no hard-coded Thecore version any more.
- Reads the ATOM's `CLAUDE.md` from `thecore`'s `samples/ATOM_CLAUDE.md` first: if that fails,
  nothing has been written.
- Shells to `rails plugin new <absolute path> -fG --skip-gemfile-entry --skip-hotwire --full
  --database=postgresql --skip-ci` (via `bundle exec`). The Dummy app runs on PostgreSQL (never
  SQLite): its `database.yml` takes the server from `PGHOST`/`PGPORT`/`PGUSER`/`PGPASSWORD`
  (default: the devcontainer's `db`) and uses `<name>_development`/`_test`/`_production`; its
  `config/boot.rb` keeps only the server and credentials of a `DATABASE_URL` and always uses
  `<name>_<RAILS_ENV>`, so the ATOM's tests never touch the host's development data. Rails' own
  CI and style (`.rubocop.yml`, `bin/rubocop`, the Dummy app's `bin/ci` and `config/ci.rb`) and
  its Propshaft settings are removed.
- **Gemfile**: `gemspec` plus `pg`, `minitest ~> 5.25` and `minitest-reporters ~> 1.8` only (plus
  a `source "<server>" do` block for a `--with` gem the host resolves from a private gem server).
- **Dummy app host pieces** (`Ability`, Devise's ORM hook, ApplicationCable base classes, and a
  stand-in for the host's asset pipeline that the Thecore engines configure at boot) and the
  ATOM's `config/initializers/abilities.rb` are written only when the chosen dependencies bring
  Devise or CanCanCan (read from the host's resolution).
- **Thin callers only**: `.github/workflows/gempush.yml` calls
  `gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3` on every push, pull requests
  to `release/3`, the nightly `schedule:` and `workflow_dispatch`; `.gitlab-ci.yml` includes the
  line's `ci/versions.yml` and `ci/gitlab/atom-ci.yml` (the GitLab nightly is a pipeline
  schedule, created by the Nightly watcher). The only input is the publish target.
- **Lint files**: `.rubocop.yml` inheriting the line's base by URL (plus `Gemspec/RequireMFA` off:
  the line publishes with an API key), `.rubocop` with `--ignore-parent-exclusion`, and a
  `.gitignore` with `Gemfile.lock`, rubocop's `.rubocop-https*` cache and the files the line's
  scripts write locally. When the host bundles `rubocop` and `rubocop-rails`, the generator runs
  `rubocop -A` on the new ATOM so Rails' templates match the line's style; otherwise it says to.
  No `config/brakeman.ignore` or `.bundler-audit.yml`: they come only with a finding to accept.
- `Rakefile` with a `test` task: the line runs `rake test` from the ATOM's root.
- **Licence** (ADR 0015 in `thecore`): `MIT` with `MIT-LICENSE` naming the author on RubyGems;
  `LicenseRef-Bancolini-Proprietary` and no MIT licence file with a private `--gem-host`.
- An empty `docs/BEHAVIOUR_INVENTORY.md` with its header (ADR 0013), filled later with the
  `behaviour-inventory` skill.
- Creates the Scaffold Files/directories `createATOM.js` always had: `db/migrate`, the
  API/RailsAdmin concern directories, `config/initializers` (`after_initialize.rb`,
  `add_to_db_migration.rb`, `assets.rb`), `config/locales` (`en.yml`/`it.yml`),
  `lib/root_actions`/`member_actions`/`collection_actions`, JS/CSS asset directories, the
  RailsAdmin main view directory, `db/seeds.rb`; and `test/support/junit_report.rb`
  (minitest-reporters, on when `JUNIT_REPORT_DIR` is set), the JUnit report the line keeps.
- `--gem-host=HOST` (default `rubygems.org`) names the gem server: the gemspec's
  `allowed_push_host` becomes `https://HOST`, and both callers publish there (GitHub:
  `publish-target: https://HOST/` with the `GEMS_REPO_CREDENTIALS` repository secret; GitLab:
  `ATOM_CI_PUBLISH_TARGET: https://HOST/`). With the default they publish to RubyGems.
- `git init`s the new ATOM directory on `release/3` with one initial commit, then **logs** (never runs) the
  exact follow-up commands to create a remote and `git submodule add -b release/3` it into the
  host app, the "Changing an ATOM" workflow, the test sequence the line runs (`bundle install &&
  (cd test/dummy && RAILS_ENV=test bin/rails db:create) && bundle exec rake test`) and the Nightly watcher
  registration — worded generically, no GitHub/GitLab assumption.
- Adds `gem "<name>", path: "vendor/submodules/<name>"` to the host app's own `Gemfile` (via
  Thor's own `gem` action) — skipped, with a warning, if the Gemfile already declares a gem with
  that name (the same real collision the `vendor/submodules/<NAME>` guard above protects against,
  one layer up: a duplicate entry for the same gem breaks the next `bundle install`). Does
  **not** run `bundle install` — same as every other generator in this gem that touches a
  Gemfile.
- Fetches a `CLAUDE.md` skeleton from `thecore`'s own `samples/ATOM_CLAUDE.md` and writes it as
  the new ATOM's `CLAUDE.md`, via `Thecore::Generators::SampleFetcher` — a shared module using
  the exact same `THECORE_SAMPLES_SOURCE` override mechanism the App template's own asset fetch
  already established (`ENV["THECORE_SAMPLES_SOURCE"]`, defaulting to `thecore`'s `master`
  branch; http(s) fetched over the network, anything else read as a local directory; read before
  anything is written, so a failure aborts with a clear message and nothing to clean up).

### `rails generate thecore:collection_action NAME`

The third sibling to `thecore:root_action`/`thecore:member_action` — structurally identical
(same shared `AtomAware`/`CompanionFiles`/`ActionCompanion` modules, same file layout, same
`--atom=NAME`/idempotent-re-run behavior). Unlike Root/Member, there's no
`addCollectionAction.js` this ports — `checkPractices.js` audited `collection_actions` but
nothing ever generated them, so this is new, not a port:

```bash
rails generate thecore:collection_action my_action
```

Its own `templates/action.rb.tt` mirrors Root Action's simplicity — `add_action "my_action",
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
rails thecore:check_practices                       # host app + every ATOM under vendor/submodules/
rails thecore:check_practices -- --atom=my_atom      # scope to a single ATOM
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

### Application Template (`rails new -m`) (thecore_generators#17/#18)

A Ruby port of `thecore_code_extension`'s `createApp.js`, as a genuine Rails application
template rather than a `thecore:*` generator — its entry point is `rails new -m`, not `rails
generate`:

```bash
rails _8.1.4.1_ new myapp --database=postgresql \
  -m https://raw.githubusercontent.com/gabrieletassoni/thecore_generators/release/3/lib/templates/app_template.rb
```

New apps start on Rails 8.1. Rails 8's `rails new` only generates Propshaft (there is no
`--asset-pipeline=sprockets` any more); the template switches the app to Sprockets, which
RailsAdmin 3 and the Thecore UI need, writes `app/assets/config/manifest.js` and links
`"application"` in the layout (Propshaft's `:app` doesn't exist in Sprockets). With Rails 7.2's
`rails new`, keep passing `--asset-pipeline=sprockets`. The app runs on the Thecore 3 runtime,
not Rails 8's defaults: jobs on Solid Queue and Action Cable on Solid Cable, both in the one
production database (ADR 0017 in thecore, #29), no Sidekiq, Redis, Solid Cache, Kamal or Thruster.
Solid Queue and Solid Cable come with the Thecore ATOMs and their install generators
(`thecore_backend_commons:install`, `thecore_background_jobs:install`, run last by the installer
chain), not Rails' multi-database setup. The template does what
`--skip-solid --skip-kamal --skip-thruster` do, so don't pass them: `--skip-kamal` would also
turn on `force_ssl`, and a Thecore installation terminates SSL at its proxy.

Run inside a devcontainer already created by the "Setup Devcontainer" VS Code command — a
bootstrap step this template doesn't invoke or modify itself (that command's own code is
untouched), even though the template's own devcontainer-asset fetch below does overwrite the
files that bootstrap step created, by design. See
[ADR 0005](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0005-app-template-scoped-to-rails-new-m-assets-sourced-from-thecore-samples.md)
for the full design and why the two stay separate).

- **Core Gemfile stack, active** — `devise`, `cancancan`, `rails_admin`, `sassc-rails`,
  `model_driven_api` (`>= 3.13.2`), `thecore_ui_rails_admin` (`>= 3.8.7`), `rails-erd`
  (`:development`). `thecore_generators` itself is added too (`~> 3.19`), `group: :development` — so the
  generated app can immediately use every generator/task documented above without a manual
  Gemfile edit first.
- **Security and runtime floors** — `thecore_backend_commons ~> 3.16` (Solid Cable),
  `thecore_background_jobs ~> 3.3` (Solid Queue) and `thecore_auth_commons >= 3.6.3` (transitive,
  listed for their floor), `rails ~> 8.1.4, >= 8.1.4.1` (never 8.2, which the 3.x ATOMs don't
  support), `puma >= 7.2.1`. Each carries its reason in a Gemfile comment; no Sidekiq or Redis
  pins.
- **What the Thecore engines need before the app can boot** — `config/initializers/00_devise_orm.rb`
  (Devise's ActiveRecord hook: the engines load `User` at boot), the pilot's empty
  `app/models/ability.rb` (permissions come from thecore_auth_commons) and
  `app/channels/application_cable/{connection,channel}.rb` (Rails 8 no longer generates them),
  written whether or not the installer chain runs.
- **The rest of the generic Thecore ecosystem, commented out** — `thecore_print_commons`,
  `thecore_tcp_debug`, `thecore_download_documents`, `thecore_dataentry_commons`, each with a
  one-line purpose comment — discoverable but off by default, the same "commented but documented"
  philosophy ADR 0005 applies to the devcontainer's `gh`/`glab` CLI mounts below.
  `thecore_settings` and `thecore_ui_commons` are named as already in the bundle (dependencies
  of the gems above), not offered.
- **`vendor/submodules/`/`vendor/external/`** — created empty (a `.keep` file each), not
  pre-wired with any submodule or gem. Per ADR 0005 these are developer-convenience clone
  locations, not template content.
- **Devcontainer/CI/CLAUDE.md**, fetched from the `thecore` repo's own `samples/` (single source
  of truth, not duplicated here) and written unconditionally, overwriting whatever the bootstrap
  "Setup Devcontainer" step created: `.devcontainer/*` (base image, plugin mounts, `gh`/`glab`
  CLI config mounts commented out by default), **both** `.gitlab-ci.yml` and
  `.github/workflows/ci.yml` (build/test/lint/deploy, no customer-specific paths — no hosting-
  profile prompt, same git-hosting-agnostic reasoning ADR 0006 established for `thecore:atom`'s
  own dual-CI generation, extended here by ADR 0007/thecore_generators#25), the security
  scanning next to them (`.github/workflows/security.yml`, and on GitLab SAST, Secret Detection,
  brakeman, bundler-audit and a `security-summary` job running `script/security_summary.rb`,
  fetched with its test `test/script/security_summary_test.rb`), the on-demand system tests
  (`test/application_system_test_case.rb` and the smoke test `test/system/sign_in_test.rb`,
  against the devcontainer's `selenium` and `ldap` services; ADR 0010 in `thecore`), and `CLAUDE.md`
  (universal sections only, project-specific sections left as TODO placeholders), plus
  `AGENTS.md` (points to `CLAUDE.md`) and `docs/agents/` (issue tracker picked from the git
  remote's host, GitHub or GitLab Issues; triage labels; domain docs). The fetch
  location is one overridable point,
  `ENV["THECORE_SAMPLES_SOURCE"]`, defaulting to the raw GitHub URL for `thecore`'s `samples/`
  at the tag the template pins (`THECORE_SAMPLES_REF`, `samples-2026-12-23`; never the moving
  `master`).
- **Test-database rule** — the generated `test/test_helper.rb` replaces whatever database
  `DATABASE_URL` names with `<app>_test` before the app boots. The devcontainer's `DATABASE_URL`
  points at development, so running tests never touches development data.
- **No root `Dockerfile`** — the `Dockerfile` and `bin/docker-entrypoint` that `rails new`
  generates are removed, so the Thecore build script (`app-compile.sh` in `thecore_devcontainer`)
  builds the app with the Thecore Dockerfile instead of Rails' own. `.dockerignore` is kept.
- **The standard installer chain** (`devise:install`, `rails_admin:install`, `active_storage:
  install`, `action_text:install`, `action_mailbox:install`, `erd:install`, then
  `thecore_backend_commons:install` (Solid Cable's `config/cable.yml`) and
  `thecore_background_jobs:install` (`bin/jobs`, the Solid Queue worker's command);
  `devise:install` with `--orm=active_record`, since this gem is the app's generator ORM;
  each preceded by the necessary `bundle install`) is genuinely optional, gated behind an
  interactive prompt (`yes?`, wrapped in `after_bundle` so it only ever runs once the gems
  above are actually bundled) — a developer bootstrapping without network access can decline
  and run these by hand later.
- **Non-interactive/unattended mode**: set `THECORE_APP_TEMPLATE_NON_INTERACTIVE` (any non-blank
  value) to bypass the installer-chain prompt above. When set, `THECORE_APP_TEMPLATE_RUN_INSTALLERS`
  (`"true"` or `"false"`) is required — the template aborts with a clear message if it's missing
  or unrecognized, rather than guessing, before it writes anything. Example:
  ```bash
  THECORE_APP_TEMPLATE_NON_INTERACTIVE=1 THECORE_APP_TEMPLATE_RUN_INSTALLERS=true \
    rails _8.1.4.1_ new myapp --database=postgresql \
    -m https://raw.githubusercontent.com/gabrieletassoni/thecore_generators/release/3/lib/templates/app_template.rb
  ```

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
