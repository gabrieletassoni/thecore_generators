# Behaviour inventory: thecore_generators

- **ATOM**: thecore_generators, release line 3 (3.20.0)
- **Last full audit**: 2026-12-13 (every seam confirmed by the maintainer)
- **Seams**: [Model and migration hook](#model-and-migration-hook) · [Association wiring](#association-wiring) · [Action generators](#action-generators) · [ATOM generator](#atom-generator) · [check_practices](#check_practices) · [App template](#app-template)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `GEN-`).
Inventory, tests and code change in the same commit.

Phase B of the ATOM test standard (thecore#43), full audit of release line 3: drafted and confirmed
by the maintainer on 2026-12-13 (every open question answered with its recommended option); disputed
entries carry their ticket.

**Seam map.** Every shipped file belongs to one seam. `lib/thecore_generators.rb`,
`lib/thecore_generators/version.rb` and `lib/thecore_generators/railtie.rb` (the `:thecore` ORM
registration and the `rake_tasks` hook) are internal to [Model and migration
hook](#model-and-migration-hook) (the rake hook is named in [check_practices](#check_practices));
`workspace_context.rb`, `atom_aware.rb` and `tty_detection.rb` are internal to the model hook
(also used by the action generators, the ATOM generator and check_practices);
`companion_files.rb` and `action_companion.rb` are internal to [Action
generators](#action-generators); `sample_fetcher.rb` is internal to [ATOM
generator](#atom-generator); `lib/tasks/thecore_generators_tasks.rake` and
`lib/thecore_generators/check_practices.rb` are [check_practices](#check_practices);
`lib/templates/app_template.rb` is [App template](#app-template). The gem has no `app/`, no
routes, no jobs and nothing that runs in production.

**What hosts load, and when.** Hosts bundle the gem only in `group :development`, so production
and test never load it. In development `Bundler.require` loads the Railtie at boot: from then on
`rails generate model`/`migration` resolve to `thecore:model`/`thecore:migration`, and
`rails thecore:check_practices` exists. The `thecore:*` generators are discovered only when
`rails generate` runs. The App template is never loaded from the gem: callers run it by URL
(`rails new -m https://raw.githubusercontent.com/gabrieletassoni/thecore_generators/release/3/lib/templates/app_template.rb`).

**Callers.** Searched in the ten host clones (`vendor/hosts/*`), MyTask IMAS (the backend), every
ATOM checkout in `vendor/submodules/*` and `vendor/atoms/*`, `thecore_code_extension` 3.15.1 and
`thecore_devcontainer` (both in the backend's `vendor/external/`), and `thecore` (`samples/`,
`docs/GUIDE.md`).

- Hosts: only MyTask IMAS (`Gemfile`, `:development`, `gem 'thecore_generators', '~> 3.2'`) and
  mytask-default (`:development`, `"~> 3.2"`) bundle it, both at 3.20.0. mydeli-default,
  mydeli-luxottica, myiot-default, myprint-default, mytrack-default, mywarehouse-bancolini,
  mywarehouse-default, mywarehouse-depetro and mywarehouse-imas do not: there plain
  `rails g model` is ActiveRecord's own.
- ATOMs: none depends on it (no gemspec or Gemfile names it); thecore_backend_commons and
  thecore_ui_rails_admin only mention it in comments (the Dummy app pieces it writes).
- `thecore_code_extension`: `commands/addModel.js` and `addMigration.js` shell out to
  `bundle install && rails g model|migration "<name>" <definition>[ --atom=NAME] --non-interactive`;
  `addRootAction.js`, `addMemberAction.js`, `addCollectionAction.js` to
  `rails g thecore:<kind>_action "<name>"[ --atom=NAME] --non-interactive`; `createATOM.js` to
  `rails g thecore:atom "<name>" --non-interactive --summary="…" --description="…" --author="…" --email="…" --url="…"[ --with="a,b"]`;
  `checkPractices.js` to `rails thecore:check_practices -- --json[ --atom=NAME][ --fix]`
  (`execAllowNonZero`, parses the `violations` array: `file`, `message`, `severity`, `fixable`);
  `createApp.js` to `THECORE_APP_TEMPLATE_NON_INTERACTIVE=1 THECORE_APP_TEMPLATE_RUN_INSTALLERS=true rails new . --database=postgresql --asset-pipeline=sprockets --skip-git -m <release/3 URL>`.
  Every command except createApp first runs `libs/thecoreGeneratorsGuard.js`, which adds
  `gem "thecore_generators", "~> 3.19"` to the host's development group when missing. Every
  command treats a zero exit status as success.
- `thecore_devcontainer`: invokes nothing; `Dockerfile.dev` installs `rails ~> 8.1.4, >= 8.1.4.1`,
  the `rails` that runs `rails new -m`, and its scripts are the canonical copies of the
  `.devcontainer/*` files the App template fetches from `thecore` `samples/`.
- `thecore`: `samples/` is the App template's and `thecore:atom`'s fetch source;
  `samples/CLAUDE.md` and `docs/GUIDE.md` document `rails generate thecore:atom NAME` and the
  template URL.

**Probes.** Values below come from probes on 2026-12-13 against 3.20.0 with the bundle CI
resolves (rails 8.1.4.1, thor 1.5.0, rubocop 1.93.0, rubocop-rails 2.38.0): `bin/rails generate`
in scratch copies of the Dummy app (a host app shape with `bin/rails`), in-process
`Generator.start` calls from a script booting the Dummy app, `Thecore::CheckPractices.run`
read-only on MyTask IMAS and the ten host clones, `thecore:atom` end to end (in a destination with
no `bin/rails`, and in the Dummy-app-shaped host), and `rails new -m` with the local template and
`THECORE_SAMPLES_SOURCE` set to a `thecore` `samples/` checkout. Scratch files and the probe
databases were removed afterwards. "Read only" marks a value taken from the code without a probe.

## Model and migration hook

`ThecoreGenerators::Railtie` (`lib/thecore_generators/railtie.rb`) registers
`config.app_generators.orm :thecore, migration: true, timestamps: true` at require time, so
`rails generate model`/`migration` resolve to `Thecore::Generators::ModelGenerator`
(`lib/generators/thecore/model/model_generator.rb`) and `MigrationGenerator`
(`lib/generators/thecore/migration/migration_generator.rb`), subclasses of ActiveRecord's own that
call `super` and add: ATOM placement (`Thecore::Generators::AtomAware`, `atom_aware.rb`, on top of
`WorkspaceContext`, `workspace_context.rb`), the opt-in concern templates
(`model/templates/api_concern.rb.tt`, `rails_admin_concern.rb.tt`) and, after
`create_migration_file`, [Association wiring](#association-wiring). `TtyDetection`
(`tty_detection.rb`) is shared with the ATOM generator. Callers: the extension's `addModel.js` /
`addMigration.js` (always `--non-interactive`, `--atom=NAME` in ATOM context), developers in MyTask
IMAS and mytask-default.

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-001 | host contract | confirmed | existing, not id-named: `test/generators/thecore/model_generator_test.rb` |
| GEN-002 | other | confirmed | existing, not id-named: `test/generators/thecore/model_generator_test.rb`, `migration_generator_test.rb` |
| GEN-003 | host contract | confirmed | existing, not id-named: `test/generators/thecore/model_generator_test.rb` |
| GEN-004 | host contract | confirmed | existing, not id-named: `test/generators/thecore/model_generator_test.rb` |
| GEN-005 | other | disputed: [#33](https://github.com/gabrieletassoni/thecore_generators/issues/33) | |
| GEN-006 | host contract | confirmed | existing, not id-named: `test/generators/thecore/model_generator_test.rb`, `migration_generator_test.rb` |
| GEN-007 | host contract | confirmed | existing, not id-named: `test/generators/thecore/model_generator_test.rb`, `migration_generator_test.rb` |
| GEN-008 | host contract | confirmed | existing, not id-named: `test/generators/thecore/workspace_context_test.rb` |
| GEN-009 | host contract | disputed: [#32](https://github.com/gabrieletassoni/thecore_generators/issues/32) | |
| GEN-010 | security | disputed: [#34](https://github.com/gabrieletassoni/thecore_generators/issues/34) | |
| GEN-011 | data integrity | confirmed | existing, not id-named: `test/generators/thecore/workspace_context_test.rb` |
| GEN-012 | other | confirmed | existing, not id-named: `test/generators/thecore/workspace_context_test.rb` |
| GEN-013 | other | confirmed | |
| GEN-014 | host contract | disputed: [#34](https://github.com/gabrieletassoni/thecore_generators/issues/34) | |

**GEN-001 Plain rails generate model is Thecore's.** Given a host app that bundles
thecore_generators, when `bin/rails g model Foo name:string`, then the output starts with
`invoke  thecore` and it creates `db/migrate/<timestamp>_create_foos.rb`, `app/models/foo.rb`
(`class Foo < ApplicationRecord`), `test/models/foo_test.rb` and `test/fixtures/foos.yml`, exit 0.
`bin/rails g migration` likewise invokes `thecore`.

**GEN-002 ActiveRecord's generators stay reachable.** Given the same app, when
`bin/rails g --help`, then the `Thecore:` group lists `thecore:atom`, `thecore:collection_action`,
`thecore:member_action`, `thecore:root_action` (not `thecore:model`/`thecore:migration`), and
`ActiveRecord:` still lists `active_record:model` and `active_record:migration`, which run
ActiveRecord's own generators when called by namespace.

**GEN-003 No concern files by default.** Given the same app, when `bin/rails g model Foo
name:string`, then no `app/models/concerns/api/foo.rb`, `app/models/concerns/rails_admin/foo.rb`
or `app/models/concerns/endpoints/foo.rb` is written and `app/models/foo.rb` has no `include` line
(ADR 0001: the defaults come from model_driven_api and thecore_ui_rails_admin).

**GEN-004 Opt-in concern templates.** Given the same app, when `bin/rails g model Bar
foo:references --with-api-concern --with-admin-concern`, then `app/models/concerns/api/bar.rb`
is `module Api::Bar` with `cattr_accessor :json_attrs` and
`self.json_attrs = ::ModelDrivenApi.smart_merge (json_attrs || {}), {}`,
`app/models/concerns/rails_admin/bar.rb` is `module RailsAdmin::Bar` with
`navigation_label I18n.t('admin.registries.label')` and `navigation_icon 'fa fa-file'`, and
`app/models/bar.rb` reads `class Bar < ApplicationRecord` / `  include Api::Bar` /
`  include RailsAdmin::Bar` / `  belongs_to :foo`. Each flag alone writes only its own file and line.

**GEN-005 Namespaced model with concern flags.** *Today*: Given the same app, when `bin/rails g model
Admin::Widget name:string --with-api-concern --with-admin-concern`, then
`app/models/concerns/api/admin/widget.rb` (`module Api::Admin::Widget`) and
`app/models/concerns/rails_admin/admin/widget.rb` are created, the output says
`File unchanged! Either the supplied flag value not found or the content has already been inserted!    app/models/admin/widget.rb`,
and `app/models/admin/widget.rb` stays `class Admin::Widget < ApplicationRecord` / `end`, exit 0. *Intended* (maintainer, 2026-12-13, [#33](https://github.com/gabrieletassoni/thecore_generators/issues/33)): the include anchor is the full class name, so `include Api::Admin::Widget` / `include RailsAdmin::Admin::Widget` land after `class Admin::Widget < ApplicationRecord`.

**GEN-006 ATOM placement from the working directory.** Given `vendor/submodules/acme/acme.gemspec`,
when `../../../bin/rails g model Inside name:string` runs from `vendor/submodules/acme`, then the
model, migration, test and fixture are written under `vendor/submodules/acme/`
(`app/models/inside.rb`, `db/migrate/<ts>_create_insides.rb`, …) and nothing under the host app's
`app/` or `db/`. A standalone `rails g migration` from there writes into
`vendor/submodules/acme/db/migrate/`.

**GEN-007 --atom places from anywhere.** Given the same ATOM, when `bin/rails g model Thing
name:string --atom=acme` runs from the host root, then `vendor/submodules/acme/app/models/thing.rb`,
`vendor/submodules/acme/db/migrate/<ts>_create_things.rb` and its test and fixture are written,
nothing in the host; a blank `--atom=` is the same as no `--atom`.

**GEN-008 The gemspec makes an ATOM.** Given `vendor/submodules/my-atom/` holding `my_atom.gemspec`,
then it is a valid ATOM (the dash-to-underscore name is accepted); a directory with neither
`<dir>.gemspec` nor the underscore variant is not. `all_atom_dirs` lists valid ATOMs alphabetically
and `[]` without `vendor/submodules`.

**GEN-009 Invalid ATOM targets are refused, with exit 0.** *Today*: Given `vendor/submodules/nogem/` with
no gemspec, when `bin/rails g model Thing2 --atom=nogem`, then it prints
`No ATOM named 'nogem' found at <app>/vendor/submodules/nogem (expected a nogem.gemspec or nogem.gemspec inside it).`,
writes nothing and exits 0; run from inside `vendor/submodules/nogem` without `--atom`, it prints
`<app>/vendor/submodules/nogem is under vendor/submodules/ but has no gemspec - not a valid Thecore ATOM.`,
writes nothing, exit 0. *Intended* (maintainer, 2026-12-13, [#32](https://github.com/gabrieletassoni/thecore_generators/issues/32)): every `thecore` generator exits **1** after printing a guard error (`exit_on_failure?` true).

**GEN-010 --atom with path segments.** *Today*: Given the same app, when `bin/rails g model Thing3
--atom=../../app`, then it prints `No ATOM named '../../app' found at <app>/vendor/submodules/../../app (expected a ../../app.gemspec or ../../app.gemspec inside it).`
and writes nothing; a path that does hold a matching `<basename>.gemspec` would be accepted as the
target (read only). *Intended* (maintainer, 2026-12-13, [#34](https://github.com/gabrieletassoni/thecore_generators/issues/34)): an `--atom` value that isn't a plain ATOM name (`/\A[a-zA-Z0-9][\w.-]*\z/`) is refused with the same `No ATOM named '<value>' found at …` message, exit 1.

**GEN-011 An enclosing ATOM is never a target.** Given an `app_root` that itself sits inside some
`vendor/submodules/<x>/` tree (an ATOM's own Dummy app, a gem's test tmp dir), when the working
directory resolves to that enclosing `<x>`, then it is ignored and files stay under `app_root`; a
working-directory ATOM equal to `app_root` is still used.

**GEN-012 Everything else is ActiveRecord's.** Given any attribute syntax ActiveRecord accepts,
then the model, migration and test contents are ActiveRecord's own unchanged templates (the hook
calls `super`); `rails g model Rec note:string --no-migration` writes no migration.

**GEN-013 Migration placement.** Given the ATOM `acme`, when `rails g migration AddBarToFoo
bar:string --atom=acme`, then the migration lands in `vendor/submodules/acme/db/migrate/`
(`db_migrate_path` override), otherwise in the app's `db/migrate` (read only for the standalone
attribute case; placement covered by `migration_generator_test.rb`).

**GEN-014 Unknown options are ignored.** *Today*: Given the same app, when `bin/rails g model Foo2
name:string --bogus-flag --non-interactive`, then `app/models/foo2.rb` and its migration are
created without any warning, exit 0; `bin/rails g thecore:root_action probe_x --non-interactive`
likewise generates the action (the action generators declare no `--non-interactive`). *Intended* (maintainer, 2026-12-13, [#34](https://github.com/gabrieletassoni/thecore_generators/issues/34)): unknown options stay ignored; the three action generators declare `--non-interactive` as a documented no-op.

## Association wiring

`Thecore::Generators::AssociationWiring` (`lib/generators/thecore/association_wiring.rb`, ADR 0003),
included by both the model and the migration generator and called after `create_migration_file`:
for each `references`/`belongs_to` attribute it writes the inverse association into
`config/initializers/concern_<target>.rb` (module `Concern<Target>`) of the invoking app or ATOM and
registers `<Target>.send(:include, Concern<Target>)` in `config/initializers/after_initialize.rb`.
Its `--non-interactive` option and the TTY check decide whether it asks the cardinality. Callers:
the extension's `addModel.js`/`addMigration.js` (always `--non-interactive`); no host or ATOM
calls the module directly. Probed by `bin/rails g` in a scratch host (non-interactive, stdin
`/dev/null`); the interactive prompt is read only (covered by `association_wiring_test.rb`).

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-015 | host contract | disputed: [#36](https://github.com/gabrieletassoni/thecore_generators/issues/36) | existing, not id-named: `test/generators/thecore/association_wiring_test.rb` |
| GEN-016 | data integrity | confirmed | existing, not id-named: `test/generators/thecore/association_wiring_test.rb` |
| GEN-017 | other | confirmed | existing, not id-named: `test/generators/thecore/association_wiring_test.rb` |
| GEN-018 | host contract | confirmed | |
| GEN-019 | host contract | disputed: [#35](https://github.com/gabrieletassoni/thecore_generators/issues/35) | |
| GEN-020 | host contract | disputed: [#35](https://github.com/gabrieletassoni/thecore_generators/issues/35) | existing, not id-named: `test/generators/thecore/association_wiring_test.rb` |
| GEN-021 | host contract | confirmed | existing, not id-named: `test/generators/thecore/association_wiring_test.rb` |
| GEN-022 | other | disputed: [#36](https://github.com/gabrieletassoni/thecore_generators/issues/36) | |
| GEN-023 | other | disputed: [#36](https://github.com/gabrieletassoni/thecore_generators/issues/36) | |

**GEN-015 The inverse side is written into a generator-owned concern.** *Today*: Given an app with
`app/models/foo.rb`, when `bin/rails g model Bar foo:references` (non-interactive), then it creates
`config/initializers/concern_foo.rb`: the seven-line `HEADER_COMMENT` ("This file is maintained by
thecore_generators … Do not hand-edit the generated section …"), then `module ConcernFoo` /
`extend ActiveSupport::Concern` / `included do` / `has_many :bars` / `end`; it creates
`config/initializers/after_initialize.rb` as `Rails.application.configure do` /
`    config.after_initialize do` / `    end` / `end` and inserts
`        Foo.send(:include, ConcernFoo)` after `config.after_initialize do`. *Intended* (maintainer, 2026-12-13, [#36](https://github.com/gabrieletassoni/thecore_generators/issues/36)): the registration goes into a `config.to_prepare do` block of `after_initialize.rb` (created with both blocks).

**GEN-016 Later references add lines, never duplicates.** Given that concern, when
`bin/rails g model Baz foo:references`, then `    has_many :bazs` is inserted right after
`included do` (newest first, above `has_many :bars`) and `after_initialize.rb` keeps a single
`Foo.send(:include, ConcernFoo)`; re-running a generator whose line is already there prints
`skip  config/initializers/concern_foo.rb already has \`has_many :bars\`` and writes nothing.

**GEN-017 The owning name comes from the table.** Given the same app, when
`bin/rails g migration AddFooToQux foo:references`, then `    has_many :quxes` is added to
`ConcernFoo` (table name from the migration name); `owner:belongs_to` is wired like `references`
(`ConcernOwner`). With `--no-migration` (`bin/rails g model Rec2 foo:references --no-migration`)
nothing is wired.

**GEN-018 Cardinality defaults to has_many without a TTY.** Given `--non-interactive`, or stdin or
stdout not a TTY, when a reference is generated, then no question is asked and the line is
`has_many :<owning table>`. With both a TTY and no flag it asks
`Inverse association on Foo for this reference (has_many/has_one/skip)?` (default `has_many`,
limited to the three answers): `has_one` writes `has_one :<owning table singular>`, `skip` writes no
concern and no registration (read only; prompt covered by `association_wiring_test.rb`).

**GEN-019 A reference to no model breaks the next boot.** *Today*: Given the same app, when
`bin/rails g model Comment commentable:references{polymorphic}`, then
`config/initializers/concern_commentable.rb` and `Commentable.send(:include, ConcernCommentable)`
are written, exit 0, and the next `bin/rails` command aborts with
`after_initialize.rb:3:in 'block (2 levels) in <top (required)>': uninitialized constant Commentable (NameError)`.
`bin/rails g migration AddOwnerToQux owner:belongs_to` with no `Owner` model does the same
(`uninitialized constant Owner`). *Intended* (maintainer, 2026-12-13, [#35](https://github.com/gabrieletassoni/thecore_generators/issues/35)): a polymorphic reference is skipped with a status line (inverse written by hand on each owner); a reference whose target model is found nowhere writes nothing and prints a yellow status naming the association to add later.

**GEN-020 The concern lives where the generator ran.** *Today*: Given a reference whose target model lives
in another ATOM or the host app, then the concern and registration are still written in the
invoking app or ATOM, no gemspec or Gemfile is edited, and a yellow `dependency` status says
`Cross-boundary reference: <Target> lives in <target>, but the generated concern was written into <own> …`
followed by one hint: `Add a gem dependency in this ATOM's gemspec, e.g.: spec.add_dependency "<atom>"`
(ATOM to ATOM), `Add a Gemfile dependency in the host app, e.g.: gem "<atom>", path: "vendor/submodules/<atom>"`
(host to ATOM) or `The target model lives in the host app; confirm this ATOM is meant to reference host-app code directly …`
(ATOM to host). A target found nowhere logs nothing. *Intended* (maintainer, 2026-12-13, [#35](https://github.com/gabrieletassoni/thecore_generators/issues/35)): a target found nowhere writes nothing (GEN-019) and its status names the association to add later.

**GEN-021 Where the target is looked up.** Given `model_root_for(class_name: "Foo", app_root:)`,
then it returns the app root when `app/models/foo.rb` exists there, else the first valid ATOM
(alphabetically) whose `app/models/foo.rb` exists, else `nil`.

**GEN-022 Registration only at boot.** *Today*: Given `after_initialize.rb` with
`Foo.send(:include, ConcernFoo)`, then the module is included once, at boot; a development code
reload gives a fresh `Foo` without it (read only). *Intended* (maintainer, 2026-12-13, [#36](https://github.com/gabrieletassoni/thecore_generators/issues/36)): new registrations run in `config.to_prepare` (boot and every reload); existing `after_initialize` lines keep working; ADR 0003 amended.

**GEN-023 The two after_initialize writers compose.** *Today*: Given `after_initialize.rb` created by an
action generator (or the ATOM generator, two-space indentation, a comment inside the block), when a
reference is wired, then the registration is inserted after the first `config.after_initialize do`
line with eight spaces of indentation, whatever created the file (read only for the ATOM generator's
indentation). *Intended* (maintainer, 2026-12-13, [#36](https://github.com/gabrieletassoni/thecore_generators/issues/36)): the registration is inserted after the first `config.to_prepare do` line, added inside `Rails.application.configure do` when missing.

## Action generators

`thecore:root_action`, `thecore:member_action`, `thecore:collection_action`
(`lib/generators/thecore/{root,member,collection}_action/*_generator.rb` and their `templates/`),
sharing `Thecore::Generators::ActionCompanion` (`action_companion.rb`: name validation,
placement, require line, precompile line, title) and `Thecore::Generators::CompanionFiles`
(`companion_files.rb`: view/JS/SCSS rendering, `after_initialize.rb` and `assets.rb` upkeep, locale
merge), with `AtomAware` for `--atom`. The same helpers serve check_practices' `--fix`. Callers:
the extension's `addRootAction.js`, `addMemberAction.js`, `addCollectionAction.js`; the
generated files run in host apps (RailsAdmin through thecore_ui_rails_admin, Action Cable through
thecore_backend_commons' `ActivityLogChannel`). Probed in-process with `Generator.start` in a
scratch app, and on a minimal generated ATOM.

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-024 | host contract | confirmed | existing, not id-named: `test/generators/thecore/root_action_generator_test.rb` |
| GEN-025 | host contract | confirmed | existing, not id-named: `test/generators/thecore/member_action_generator_test.rb` |
| GEN-026 | host contract | confirmed | existing, not id-named: `test/generators/thecore/root_action_generator_test.rb`, `member_action_generator_test.rb`, `collection_action_generator_test.rb` |
| GEN-027 | host contract | disputed: [#32](https://github.com/gabrieletassoni/thecore_generators/issues/32) | existing, not id-named: `test/generators/thecore/root_action_generator_test.rb`, `member_action_generator_test.rb`, `collection_action_generator_test.rb` |
| GEN-028 | other | disputed: [#37](https://github.com/gabrieletassoni/thecore_generators/issues/37) | existing, not id-named: `test/generators/thecore/root_action_generator_test.rb` |
| GEN-029 | other | disputed: [#37](https://github.com/gabrieletassoni/thecore_generators/issues/37) | existing, not id-named: `test/generators/thecore/root_action_generator_test.rb`, `collection_action_generator_test.rb` |
| GEN-030 | other | confirmed | existing, not id-named: `test/generators/thecore/root_action_generator_test.rb`, `member_action_generator_test.rb`, `collection_action_generator_test.rb` |
| GEN-031 | data integrity | disputed: [#37](https://github.com/gabrieletassoni/thecore_generators/issues/37) | |
| GEN-032 | data integrity | disputed: [#37](https://github.com/gabrieletassoni/thecore_generators/issues/37) | existing, not id-named: `test/generators/thecore/root_action_generator_test.rb` |
| GEN-033 | data integrity | disputed: [#38](https://github.com/gabrieletassoni/thecore_generators/issues/38) | |
| GEN-034 | security | disputed: [#39](https://github.com/gabrieletassoni/thecore_generators/issues/39) | |
| GEN-035 | host contract | disputed: [#40](https://github.com/gabrieletassoni/thecore_generators/issues/40) | |

**GEN-024 Root action in the host app.** Given a host app with no `after_initialize.rb`,
`assets.rb` or locale file other than `multi.yml`/`empty.yml`, when
`thecore:root_action hello_world`, then it creates `config/root_actions/hello_world.rb`
(`RailsAdmin::Config::Actions.add_action "hello_world", :base, :root do`, `show_in_sidebar true`,
`show_in_navigation false`, `breadcrumb_parent [nil]`, `visible? authorized?`, `member false`,
`collection false`, `link_icon 'fas fa-file'`, `http_methods [:get]`, a JSON branch that
broadcasts `{ topic: :hello_world, status: 200, message: "Hello World!" }` on `"messages"` and
renders `{message: "Hello World!"}`), `app/views/rails_admin/main/hello_world.html.erb`,
`app/assets/javascripts/rails_admin/actions/hello_world.js`,
`app/assets/stylesheets/rails_admin/actions/hello_world.scss`, `after_initialize.rb` with
`        require Rails.root.join('config', 'root_actions', 'hello_world').to_s`, `assets.rb` (the
commented example, then
`Rails.application.config.assets.precompile += %w( rails_admin/actions/hello_world.js rails_admin/actions/hello_world.css )`)
and the locale entries (GEN-031).

**GEN-025 Member and collection actions.** Given the same app, when
`thecore:member_action approve`, then `config/member_actions/approve.rb` has
`add_action "approve", :base, :member`, `http_methods [:get, :patch]`, a PATCH form branch that
flashes `I18n.t("Successfully clicked on sample action")` and redirects to the index, and an XHR GET
branch rendering `{ message: "Hello from approve" }`; its view has a `form_with(url: approve_path,
html: { method: :patch })` and a button with `data-url="<%= rails_admin.approve_path %>"`.
`thecore:collection_action export_all` writes `config/collection_actions/export_all.rb` with
`add_action "export_all", :base, :collection` and no sidebar/navigation/breadcrumb overrides, and
companions byte-identical to the root action's.

**GEN-026 ATOM placement.** Given `vendor/submodules/acme/acme.gemspec`, when
`thecore:member_action approve --atom=acme` (or from inside the ATOM), then it writes
`vendor/submodules/acme/lib/member_actions/approve.rb`, the view/JS/SCSS under the ATOM's `app/`,
`config/initializers/after_initialize.rb` with `        require 'member_actions/approve'`, the
ATOM's `assets.rb`, and, the ATOM having no locale file, `config/locales/en.yml` and `it.yml`
(`en:` / `it:` plus the entry). Nothing is written in the host.

**GEN-027 Name validation.** *Today*: Given the same app, when the name is `9x`, `CamelName`, `ns/thing`
or `Bad-Name`, then it prints `'9x' is not a valid root action name - use snake_case, starting with
a lowercase letter or underscore (a leading digit would make the generated \`topic: :9x\` symbol
invalid Ruby).` (with the kind's wording: `member action`, `collection action`), writes nothing and
exits 0; `_x` is accepted (`config/root_actions/_x.rb`). *Intended* (maintainer, 2026-12-13, [#32](https://github.com/gabrieletassoni/thecore_generators/issues/32)): the same message, writing nothing, exit **1**.

**GEN-028 Re-running is idempotent.** *Today*: Given `hello_world` already generated, when
`thecore:root_action hello_world` again, then the four files are `identical`, and the output says
`skip  config/initializers/after_initialize.rb already requires it` and
`skip  config/initializers/assets.rb already has the precompile line`; the locale entry is
rewritten with the same value. *Intended* (maintainer, 2026-12-13, [#37](https://github.com/gabrieletassoni/thecore_generators/issues/37)): files already holding the entry stay byte-identical.

**GEN-029 Locale entry shape and target files.** *Today*: Given locale files, when an action `hello_world`
is generated, then every `config/locales/*.yml` gets
`<lang>.admin.actions.hello_world = { menu: "Hello World", title: "Hello World", breadcrumb: "Hello World" }`
(title: the name split on `_` and capitalised), where `<lang>` is the file's single top-level key
(`devise.en.yml` → `en`) or, otherwise, the file name without `.yml`; with no `*.yml` at all,
`en.yml` and `it.yml` are created first. *Intended* (maintainer, 2026-12-13, [#37](https://github.com/gabrieletassoni/thecore_generators/issues/37)): the entry goes under every top-level key that is a locale; an empty file uses its name's locale (`devise.en.yml` → `en`) or is skipped.

**GEN-030 Missing after_initialize.rb and assets.rb are created.** Given neither file, then
`after_initialize.rb` is created from the four-space skeleton and `assets.rb` from the commented
`# PLEASE, uncomment if needed.` example before their lines are added; existing files only get the
line appended or inserted.

**GEN-031 Locale files are re-serialised.** *Today*: Given `config/locales/en.yml` with comment lines and
`  hello: "Hello world"`, when an action is generated, then the file becomes `---` / `en:` /
`  hello: Hello world` / `  admin:` / `    actions:` / `      do_it:` / `        menu: Do It` /
`        title: Do It` / `        breadcrumb: Do It`, comments gone. *Intended* (maintainer, 2026-12-13, [#37](https://github.com/gabrieletassoni/thecore_generators/issues/37)): a file already holding the entry stays byte-identical; a rewritten file whose re-dump loses formatting gets a status line saying so.

**GEN-032 Multi-locale and empty files get a file-named key.** *Today*: Given `multi.yml` = `en:` `a: 1`,
`it:` `a: 2` and an empty `empty.yml`, when `thecore:root_action hello_world`, then `multi.yml`
keeps `en`/`it` and gains `multi: admin: actions: hello_world: …`, and `empty.yml` becomes
`--- empty: admin: actions: hello_world: …`. *Intended* (maintainer, 2026-12-13, [#37](https://github.com/gabrieletassoni/thecore_generators/issues/37)): `multi.yml` gets the entry under `en` and `it`; `empty.yml` (not a locale name) is skipped with a status line.

**GEN-033 An unloadable locale file stops the run half-way.** *Today*: Given `it.yml` containing
`hello: &h "Ciao"` / `hi: *h`, when `thecore:member_action do_it`, then the action file, the three
companions, the require line and `assets.rb` are written, `devise.en.yml` and `en.yml` are rewritten,
and the run ends with `Psych::AliasesNotEnabled` (exit 1), leaving `it.yml` and the files after it
untouched; a date value (`d: 2026-01-01`) ends it with `Psych::DisallowedClass`. *Intended* (maintainer, 2026-12-13, [#38](https://github.com/gabrieletassoni/thecore_generators/issues/38)): such a file is skipped with a yellow status naming it, and the run goes on.

**GEN-034 Starter JS renders server text as HTML.** *Today*: Given the generated JS, then the response
`message` (and the Action Cable `data["message"]` for topic `<name>`) is assigned to
`document.getElementById('<name>-response').innerHTML`; the handler is attached on `turbo:load`,
subscribes once to `ActivityLogChannel` through `App.cable`, and reads the URL from the button's
`data-url`. *Intended* (maintainer, 2026-12-13, [#39](https://github.com/gabrieletassoni/thecore_generators/issues/39)): `textContent` in the three templates.

**GEN-035 Generated actions need RailsAdmin and an asset pipeline.** *Today*: Given a target whose boot has
no `config.assets` (a Dummy app without asset gem and without the ATOM generator's stub) or no
RailsAdmin, when an action is generated there, then its next boot fails with
`undefined method 'assets' for an instance of Rails::Application::Configuration (NoMethodError)`
from `config/initializers/assets.rb`, and with `uninitialized constant RailsAdmin::Config` from the
required action file once assets are stubbed. In a Thecore host app (Sprockets + RailsAdmin) both
load. *Intended* (maintainer, 2026-12-13, [#40](https://github.com/gabrieletassoni/thecore_generators/issues/40)): in ATOM context the action generators stop with a clear error (exit 1) when the gemspec doesn't depend on `thecore_ui_rails_admin` (directly or through the host lockfile).

## ATOM generator

`rails generate thecore:atom NAME` (`Thecore::Generators::AtomGenerator`,
`lib/generators/thecore/atom/atom_generator.rb`, templates `abilities.rb.tt` and `seeds.rb.tt`,
ADR 0006 partially superseded by ADR 0012, ADR 0011/0013/0015) with `SampleFetcher`
(`sample_fetcher.rb`) for `CLAUDE.md`. Task order: the guards (name, `vendor/submodules`, existing
ATOM, `--gem-host`, non-interactive fields), metadata, `--with` dependencies, `rails plugin new`,
the Dummy app's database and host pieces, scaffold directories and files, locales, removal of
Rails' CI/style files, CI callers, lint files, Behaviour inventory, JUnit report, Rakefile, Gemfile,
gemspec, lint preparation and autocorrect, `CLAUDE.md`, `git init` + commit, host Gemfile entry.
Shell-outs: `bundle exec rails plugin new`, `bundle exec rubocop -A`, `git init/add/commit`, all
with the name and the free-text author/email Shellwords-escaped. Callers: the extension's
`createATOM.js` (from the host root, always `--non-interactive` with every field, `--with` from
its multi-select); developers in MyTask IMAS and mytask-default. Probed end to end with MyTask
IMAS's `Gemfile.lock` (thecore_backend_commons 3.19.x) in a destination without `bin/rails` (as the
suite does) and in a Dummy-app-shaped host with `bin/rails`.

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-036 | host contract | disputed: [#32](https://github.com/gabrieletassoni/thecore_generators/issues/32) | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-037 | other | confirmed | |
| GEN-038 | host contract | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-039 | host contract | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-040 | host contract | disputed: [#41](https://github.com/gabrieletassoni/thecore_generators/issues/41) | |
| GEN-041 | host contract | confirmed | |
| GEN-042 | data integrity | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-043 | host contract | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-044 | other | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-045 | security | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-046 | security | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-047 | security | disputed: [#43](https://github.com/gabrieletassoni/thecore_generators/issues/43) | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-048 | other | disputed: [#42](https://github.com/gabrieletassoni/thecore_generators/issues/42) | |
| GEN-049 | other | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-050 | external integrations | disputed: [#41](https://github.com/gabrieletassoni/thecore_generators/issues/41) | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-051 | security | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-052 | host contract | confirmed | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |
| GEN-053 | other | disputed: [#41](https://github.com/gabrieletassoni/thecore_generators/issues/41) | existing, not id-named: `test/generators/thecore/atom_generator_test.rb` |

**GEN-036 Guards run before anything is written.** *Today*: Given a host root, then, in this order and each
writing nothing: a name not matching `/\A[a-z][a-z0-9_-]*\z/` (`'bad name'`) prints
`'bad name' is not a valid ATOM name - use lowercase letters, digits, underscores, or hyphens, starting with a letter (e.g. tcp_debugger).`;
no `vendor/submodules` prints `vendor/submodules does not exist under <root> - run \`rails generate thecore:atom\` from a Thecore host app root …`;
an existing `vendor/submodules/<name>` prints `vendor/submodules/<name> already exists - choose a different name, …`;
`--gem-host=gems.example.com/path` prints `--gem-host=… is not a gem server host name - pass only the host …`;
non-interactively, missing or invalid fields print
`Missing required flags for --non-interactive: --summary, --description, --author, --email, --url`
(only the failing ones; email must contain `@`, url must start with `http`). Through `bin/rails g`
every one exits 0. *Intended* (maintainer, 2026-12-13, [#32](https://github.com/gabrieletassoni/thecore_generators/issues/32)): every guard exits **1** through `bin/rails g`.

**GEN-037 Names are underscored.** Given `thecore:atom my-atom`, then the ATOM is
`vendor/submodules/my_atom`, gem `my_atom`, and the host Gemfile gets
`gem "my_atom", path: "vendor/submodules/my_atom"`.

**GEN-038 Non-interactive when told or when there is no TTY.** Given `--non-interactive`, or stdin
or stdout not a TTY, then no prompt is shown, the five fields come only from the options and the
dependencies only from `--with` (none when absent). Interactively each field is asked
(`Enter the summary of the ATOM, i.e. TCP Debugger:` …) until valid
(`The <field> is not valid. Please try again.`), and
`Thecore ATOMs this ATOM depends on (comma separated, empty for none):` is asked until every name
resolves; `--with` given interactively skips that prompt.

**GEN-039 Dependencies come from the host's lockfile.** Given a host `Gemfile.lock` resolving
thecore_backend_commons 3.19.x, when `--with=thecore_backend_commons`, then the gemspec has
`spec.add_dependency 'thecore_backend_commons', '~> 3.19'` after the Rails line and
`lib/<name>.rb` starts with `require 'thecore_backend_commons'`. A name the lockfile doesn't resolve
fails with `Not resolved by this host app's Gemfile.lock: <names>. Add each Thecore ATOM to the host app first (thecore ADR 0012), or check the name.`;
no lockfile with names given fails with `<root>/Gemfile.lock not found: --with needs the host app's resolved versions, run bundle install first.`;
both before `rails plugin new`. Names are split on `,`, stripped, de-duplicated; empty means none.
A dependency the host resolves from a gem server other than rubygems.org adds
`source "<server>" do` / `  gem "<name>"` / `end` to the ATOM's Gemfile.

**GEN-040 The engine is created with rails plugin new.** *Today*: Given a destination with no `bin/rails`
above `vendor/submodules`, then it runs, from `vendor/submodules`,
`bundle exec rails plugin new <name> -fG --skip-gemfile-entry --skip-hotwire --full --database=postgresql --skip-ci`
(abort on failure). Given a host with a standard `bin/rails`, the same command is executed by the
host's `bin/rails` from the host root: the engine lands in `<host>/<name>/` and the run stops at
`The file <host>/vendor/submodules/<name>/test/dummy/config/boot.rb does not appear to exist`, exit 0. *Intended* (maintainer, 2026-12-13, [#41](https://github.com/gabrieletassoni/thecore_generators/issues/41)): `rails plugin new` gets the ATOM's absolute path and lands in `vendor/submodules/<name>` from any working directory; an end-to-end test runs from a host with `bin/rails`.

**GEN-041 The Dummy app's host pieces follow the dependencies.** Given no `--with`, then the Dummy
app gets only the PostgreSQL `database.yml` (host `ENV.fetch("PGHOST", "db")`, port 5432, user and
password `postgres`, databases `<name>_development/_test/_production`), the `DATABASE_URL` rule in
`test/dummy/config/boot.rb` (a `postgres*` URL keeps its server and gets path `/<name>_<RAILS_ENV>`),
no `abilities.rb` and no assets stub; its suite passes (`1 runs, 1 assertions, 0 failures`). Given
dependencies whose closure in the host lockfile brings `devise` or `cancancan`, it also gets
`test/dummy/app/models/ability.rb` (empty `Ability`), `test/dummy/config/initializers/devise.rb`,
`ApplicationCable::Connection`/`Channel` (kept if present) and
`config.assets = ActiveSupport::OrderedOptions.new.merge!(paths: [], precompile: [])` after
`config.load_defaults`; `config/initializers/abilities.rb` (`Abilities::<ClassName>`) only when the
closure brings `cancancan`.

**GEN-042 Database rule protects the host's data.** Given `DATABASE_URL` pointing at the host's
development database, when anything boots the generated Dummy app, then it uses `<name>_<RAILS_ENV>`
on the same server, never the URL's database.

**GEN-043 Scaffold files.** Given a successful run, then `.keep` files exist in `db/migrate`,
`app/models/concerns/api`, `app/models/concerns/rails_admin`, `config/initializers`,
`config/locales`, `lib/root_actions`, `lib/member_actions`, `lib/collection_actions`,
`app/assets/javascripts`, `app/assets/stylesheets`, `app/views/rails_admin/main`; plus
`config/initializers/after_initialize.rb` (two-space skeleton with a commented
`# require "root_actions/tcp_debug"`), `config/initializers/add_to_db_migration.rb`
(`Rails.application.config.paths["db/migrate"] << File.expand_path("../../db/migrate", __dir__)`),
`config/initializers/assets.rb` (commented example), `db/seeds.rb`
(`puts "Seeding Data into DB from <name>"`), `config/locales/en.yml` (`en:`) and `it.yml` (`it:`).
Rails' `.rubocop.yml`, `bin/rubocop`, `test/dummy/bin/ci`, `test/dummy/config/ci.rb`,
`test/dummy/config/initializers/assets.rb` and the `config.assets.quiet` lines are removed.

**GEN-044 Test, build and inventory files.** Given a successful run, then the `Rakefile` loads the
engine tasks and defines `Rake::TestTask` `test` over `test/**/*_test.rb` as the default task; the
Gemfile is `source "https://rubygems.org"`, `gemspec`, `gem "pg"`, `gem "minitest", "~> 5.25"`,
`gem "minitest-reporters", "~> 1.8"`; `test/support/junit_report.rb` (active only with
`JUNIT_REPORT_DIR`) is required after `rails/test_help`; `docs/BEHAVIOUR_INVENTORY.md` starts
`# Behaviour inventory: <name>` with `release line 3 (0.1.0)`, `Last full audit: none`,
`Seams: none yet`.

**GEN-045 Gemspec and licence.** Given `--gem-host=https://Gems.Example.com/`, then the host is
normalised to `gems.example.com` and the gemspec has the Rails line `'>= 8.1', '< 8.2'`,
`required_ruby_version = '>= 3.3'`, authors/email/homepage/summary/description from the options as
escaped string literals (`--summary='… #{x}'` → `"… \#{x}"`, no interpolation),
`license = 'LicenseRef-Bancolini-Proprietary'`, `allowed_push_host = 'https://gems.example.com'`,
`source_code_uri = spec.homepage`, `changelog_uri` on `release/3`; `MIT-LICENSE` is deleted and
dropped from `spec.files`. With the default `rubygems.org` (or `RubyGems.org`): `license = 'MIT'`,
`allowed_push_host = 'https://rubygems.org'` and `MIT-LICENSE` names `Copyright <year> <author>`.

**GEN-046 CI callers of the ATOM CI line.** Given a successful run, then
`.github/workflows/gempush.yml` (`name: ATOM CI`) triggers on `push`, `pull_request` to
`release/3`, `schedule` `0 4 * * *` and `workflow_dispatch`, has `permissions: contents: write`
and one job `uses: gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3` with
`publish-target: rubygems` and `RUBYGEMS_AUTH_TOKEN: ${{ secrets.RUBYGEMS_AUTH_TOKEN }}`, or
`publish-target: https://gems.example.com/` and `RUBYGEMS_AUTH_TOKEN: ${{ secrets.GEMS_REPO_CREDENTIALS }}`;
`.gitlab-ci.yml` includes `https://raw.githubusercontent.com/gabrieletassoni/thecore/atom-ci/v3/ci/versions.yml`
and `…/ci/gitlab/atom-ci.yml` with `ATOM_CI_PUBLISH_TARGET` `rubygems` or `https://gems.example.com/`.
No licence gate input (report-only).

**GEN-047 Lint and ignore files.** *Today*: Given a successful run, then `.rubocop.yml` inherits
`https://raw.githubusercontent.com/gabrieletassoni/thecore/atom-ci/v3/ci/rubocop.yml` and disables
`Gemspec/RequireMFA`, `.rubocop` is `--ignore-parent-exclusion`, and `.gitignore` lists
`Gemfile.lock`, `.rubocop-https*`, `/.atom-ci/`, `Gemfile.atom-ci*`, `/sbom/`, `/licences/`,
`/coverage/`, `/.bundle/`, `/pkg/`, `*.gem`, `/tmp/`, `/log/*.log`, `/test/dummy/db/*.sqlite3`,
`/test/dummy/log/*.log`, `/test/dummy/storage/`, `/test/dummy/tmp/` (no `.env*`, no `*.key`). *Intended* (maintainer, 2026-12-13, [#43](https://github.com/gabrieletassoni/thecore_generators/issues/43)): `.gitignore` also lists `/.env*` and `/test/dummy/config/*.key`.

**GEN-048 Free text in generated Ruby.** *Today*: Given `--summary='Sum \0 with "q" #{x}'`, then
`lib/probe_atom.rb` gets the comment `# Sum module ProbeAtom with "q" #{x}` above `module ProbeAtom`
(whitespace runs collapsed to one space, `\0` expanded to the matched `module ProbeAtom`); the
empty engine route block gets `# This ATOM's routes.`. *Intended* (maintainer, 2026-12-13, [#42](https://github.com/gabrieletassoni/thecore_generators/issues/42)): the block form of `gsub_file`: the text is written as given.

**GEN-049 Lint autocorrect with the host's rubocop.** Given `rubocop` and `rubocop-rails` in the
running bundle, then `BUNDLE_GEMFILE=<running Gemfile> bundle exec rubocop -A --format quiet` runs in
the ATOM (`36 files inspected, 186 offenses detected, 186 offenses corrected`); remaining offences
print a yellow `lint` status. Without them it prints
`rubocop and rubocop-rails are not in this app's bundle: run \`rubocop -A\` in vendor/submodules/<name> before the first push (the ATOM CI line lints every push)`.

**GEN-050 CLAUDE.md from thecore samples.** *Today*: Given `THECORE_SAMPLES_SOURCE` unset or blank, then
`CLAUDE.md` is fetched from
`https://raw.githubusercontent.com/gabrieletassoni/thecore/master/samples/ATOM_CLAUDE.md`
(a trailing `/` on the variable is tolerated; a non-http value is a local directory). A failure
aborts (SystemExit) with `Failed to fetch ATOM_CLAUDE.md from <source> (<class>: <message>) -- aborting the thecore:atom generator. Set THECORE_SAMPLES_SOURCE to override the source. If this left a partially-generated directory behind, remove it before retrying.` *Intended* (maintainer, 2026-12-13, [#41](https://github.com/gabrieletassoni/thecore_generators/issues/41)): the fetch happens before anything is written, and the message no longer mentions a partial directory.

**GEN-051 Local git repository with escaped identity.** Given `--author='A \1 "B"' --email=a@b`,
then it runs `git init -q -b release/3`, `git add -A` and
`git -c user.name=A\ \\1\ \"B\" -c user.email=a@b commit -q -m "Initial commit"` in the ATOM: one
commit by `A \1 "B <a@b>` on `release/3`, no remote, and a yellow `next_steps` status with the
remote, `git submodule add -b release/3`, path-gem, publish and test instructions (the published
gem line inside the private `source` block when `--gem-host` is set). A failed commit prints a red
`warning` instead; `git init`/`add` failures abort.

**GEN-052 Host Gemfile entry.** Given a host Gemfile without the gem, then
`gem "probe_atom", path: "vendor/submodules/probe_atom"` is appended at the end, outside any group;
given an existing `gem "probe_atom"…` line it prints
`skip  Gemfile already declares 'probe_atom' - not adding a second entry`.

**GEN-053 A late failure leaves the ATOM half-made.** *Today*: Given a failure after `rails plugin new`
(the `CLAUDE.md` fetch, or GEN-040's missing `boot.rb`), then the partial
`vendor/submodules/<name>` stays and a retry with the same name is refused by GEN-036's
"already exists" guard until it is removed by hand. *Intended* (maintainer, 2026-12-13, [#41](https://github.com/gabrieletassoni/thecore_generators/issues/41)): `CLAUDE.md` is fetched into memory before `rails plugin new`, so its failure creates nothing.

## check_practices

`rails thecore:check_practices -- [--json] [--atom=NAME] [--fix]`
(`lib/tasks/thecore_generators_tasks.rake`, loaded by the Railtie's `rake_tasks`, task depends on
`:environment`) over `Thecore::CheckPractices` (`lib/thecore_generators/check_practices.rb`:
`run`, `Runner`, `Violation`, `Reporter`, `GenericFixTarget`; ADR 0001/0004). Three checks per
root (Scaffold Files, Models, Actions); `--fix` runs each fixable violation's lambda, which goes
through the action generators' own templates and `CompanionFiles` helpers, then re-scans. Callers:
the extension's `checkPractices.js` (`--json`, `--atom`, `--fix`, `execAllowNonZero`); no host
CI or rake task runs it. Probed in-process in a scratch app and read-only on MyTask IMAS and the
ten host clones (`Thecore::CheckPractices.run(app_root:)`, no `--fix`).

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-054 | host contract | disputed: [#45](https://github.com/gabrieletassoni/thecore_generators/issues/45) | existing, not id-named: `test/tasks/check_practices_task_test.rb` |
| GEN-055 | host contract | confirmed | existing, not id-named: `test/tasks/check_practices_task_test.rb` |
| GEN-056 | other | disputed: [#44](https://github.com/gabrieletassoni/thecore_generators/issues/44) | existing, not id-named: `test/tasks/check_practices_task_test.rb` |
| GEN-057 | other | confirmed | existing, not id-named: `test/tasks/check_practices_task_test.rb` |
| GEN-058 | other | disputed: [#44](https://github.com/gabrieletassoni/thecore_generators/issues/44) | existing, not id-named: `test/tasks/check_practices_actions_test.rb` |
| GEN-059 | data integrity | confirmed | existing, not id-named: `test/tasks/check_practices_actions_test.rb` |
| GEN-060 | other | disputed: [#38](https://github.com/gabrieletassoni/thecore_generators/issues/38) | |
| GEN-061 | host contract | disputed: [#44](https://github.com/gabrieletassoni/thecore_generators/issues/44) | |

**GEN-054 Task contract.** *Today*: Given violations, when `rails thecore:check_practices`, then it prints
them grouped by file (`<file>:` then `  [ERROR] <message>` / `  [WARNING] <message>`, files sorted)
and exits 1; with none it prints `✅ No violations found.` and exits 0. `-- --json` prints
`{"violations":[{"file":…,"line":0,"message":…,"severity":"error"|"warning","fixable":…,"code":…}]}`
(`line` is always 0). Flags must follow `--`; an unknown flag raises `OptionParser::InvalidOption`
(read only). *Intended* (maintainer, 2026-12-13, [#45](https://github.com/gabrieletassoni/thecore_generators/issues/45)): exit 1 only when an `error` remains.

**GEN-055 Scope.** Given no `--atom`, then the host root and every valid ATOM under
`vendor/submodules/` (alphabetically) are scanned; `--atom=NAME` scans only that ATOM; an unknown
name aborts with `No ATOM named 'nope' found at <root>/vendor/submodules/nope (expected a nope.gemspec or nope.gemspec inside it).`,
exit 1. ATOMs bundled from a gem server are not scanned.

**GEN-056 Scaffold Files.** *Today*: Given a root, then a missing `config/initializers/after_initialize.rb`
or `assets.rb` is `Missing Scaffold File: after_initialize.rb` (`missing_after_initialize`,
`missing_assets`), and one without `Rails.application.configure do` /
`Rails.application.config.assets.precompile` (a commented line counts) is
`<file> is missing the \`<marker>\` marker` (`missing_<x>_marker`); all errors, never fixable. *Intended* (maintainer, 2026-12-13, [#44](https://github.com/gabrieletassoni/thecore_generators/issues/44)): the two files are required only in roots with at least one action.

**GEN-057 Models.** Given `app/models/foo.rb` with no concern include, then no model violation
(ADR 0001). Given `include Api::Foo` and `include RailsAdmin::Foo` with only
`app/models/concerns/api/foo.rb` = `module Api::Foo` / `end`, then three errors:
`Foo: api concern missing 'extend ActiveSupport::Concern' marker`,
`Foo: api concern missing 'cattr_accessor :json_attrs' marker` (`api_concern_missing_marker`) and
`Foo: includes RailsAdmin::Foo but its concern file is missing` (`orphan_rails_admin_include`);
`include Api::FooBar` does not count as `Api::Foo`. None is fixable.

**GEN-058 Actions.** *Today*: Given action files in `config/<kind>s/` (host) or `lib/<kind>s/` (ATOM),
then: a file without `RailsAdmin::Config::Actions.add_action` or `http_methods` is
`action_file_missing_marker` (not fixable); a missing view/JS/SCSS companion is
`missing_companion_view|js|scss` (fixable: regenerated from that kind's own template); a companion
without its marker (`stylesheet_link_tag`/`javascript_include_tag`, `document.addEventListener('turbo:load'`,
`@keyframes sk-bounce`) is `companion_*_missing_marker` (not fixable); a missing require line in an
existing `after_initialize.rb` is `missing_action_require_line` (fixable); a locale file without
`<lang>.admin.actions.<name>` is a `warning` `missing_action_locale_entry` (fixable, written into
every locale file). Probe: after deleting `hello_world.js` and adding `fr.yml`, the scan reports
`missing_companion_js` and two `missing_action_locale_entry` for `fr.yml`; `--fix` recreates the
JS and the entries and the re-scan is `[]`. *Intended* (maintainer, 2026-12-13, [#44](https://github.com/gabrieletassoni/thecore_generators/issues/44)): `companion_*_missing_marker` are warnings.

**GEN-059 Fixes land in the root they were found in.** Given `--fix`, then each fix runs with
`destination_root` set to the violation's root (host or ATOM), even when the process's working
directory is inside another ATOM; a companion shared by two kinds with the same name is created
once, without a collision prompt; an existing file is never overwritten.

**GEN-060 Unloadable locale files crash the audit.** *Today*: Given a `config/locales/*.yml` with
`a: &x 1` / `b: *x`, then `Thecore::CheckPractices.run` raises `Psych::AliasesNotEnabled`; with
`d: 2026-01-01` it raises `Psych::DisallowedClass`. *Intended* (maintainer, 2026-12-13, [#38](https://github.com/gabrieletassoni/thecore_generators/issues/38)): one non-fixable `unreadable_locale_file` warning per such file, and the audit goes on.

**GEN-061 The fleet today.** *Today*: Given the release/3 checkouts on 2026-12-13, then the scan reports
MyTask IMAS 33 (`missing_after_initialize` 4, `missing_assets` 8, `companion_view_missing_marker` 6,
`missing_companion_js` 4, `missing_companion_scss` 4, `missing_action_locale_entry` 4, …),
mydeli-default 18, mydeli-luxottica 13, myiot-default 10, myprint-default 4, mytask-default 16,
mytrack-default 73, mywarehouse-bancolini 86, mywarehouse-default 87, mywarehouse-depetro 71,
mywarehouse-imas 0; `vendor/submodules/model_driven_api` lacks both scaffold files in every host
that has it. *Intended* (maintainer, 2026-12-13, [#44](https://github.com/gabrieletassoni/thecore_generators/issues/44)): roots without actions need no scaffold files and companion marker misses are warnings, so the audit flags real breakage.

## App template

`lib/templates/app_template.rb`, applied by `rails new … -m <URL or path>` (ADR 0005/0007,
thecore_generators#17/#18/#23/#25/#27/#28/#29). It runs standalone: it can't require this gem's
code, so it carries its own copy of the samples fetch and of the Dummy-app host pieces. Callers:
the extension's `createApp.js` (non-interactive, installers on, `--skip-git`, then its own
`.gitignore`, git init and DB setup); developers following `thecore` `docs/GUIDE.md` §3.2.1.
`thecore_devcontainer` provides the `rails` that runs it and the canonical `.devcontainer/*`
scripts that `thecore` `samples/devcontainer/` copies. Probed with `rails new myapp
--database=postgresql --skip-git -m <local template>` and `THECORE_SAMPLES_SOURCE` set to a local
`samples/`, installers off; the installer chain is read only (covered by S3).

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-062 | host contract | disputed: [#48](https://github.com/gabrieletassoni/thecore_generators/issues/48) | existing, not id-named: `test/templates/app_template_test.rb` |
| GEN-063 | host contract | confirmed | existing, not id-named: `test/templates/app_template_test.rb` |
| GEN-064 | host contract | confirmed | existing, not id-named: `test/templates/app_template_test.rb` |
| GEN-065 | security | disputed: [#46](https://github.com/gabrieletassoni/thecore_generators/issues/46) | existing, not id-named: `test/templates/app_template_test.rb` |
| GEN-066 | security | confirmed | |
| GEN-067 | data integrity | confirmed | existing, not id-named: `test/templates/app_template_test.rb` |
| GEN-068 | host contract | confirmed | existing, not id-named: `test/templates/app_template_test.rb` |
| GEN-069 | other | disputed: [#47](https://github.com/gabrieletassoni/thecore_generators/issues/47) | existing, not id-named: `test/templates/app_template_test.rb` |
| GEN-070 | host contract | confirmed | existing, not id-named: `test/templates/app_template_test.rb` (S3, opt-in) |

**GEN-062 Gemfile stack.** *Today*: Given `rails new myapp … -m <template>`, then the Gemfile ends with
`gem "devise"`, `gem "cancancan"`, `gem "rails_admin"`, `gem "sassc-rails"`,
`gem "model_driven_api", "~> 3.13", ">= 3.13.2"`, `gem "thecore_ui_rails_admin", "~> 3.8", ">= 3.8.7"`,
`gem "thecore_backend_commons", "~> 3.16"`, `gem "thecore_background_jobs", "~> 3.3"`,
`gem "thecore_auth_commons", "~> 3.6", ">= 3.6.3"`, `gem "rails-erd", group: :development`,
`gem "thecore_generators", "~> 3.13", group: :development`, then the commented optional ATOMs
(`thecore_print_commons`, `thecore_tcp_debug`, `thecore_download_documents`,
`thecore_dataentry_commons`); Rails' lines become `gem "rails", "~> 8.1.4", ">= 8.1.4.1"` and
`gem "puma", ">= 7.2.1"`, and `propshaft` becomes `gem "sprockets-rails"` (layout
`stylesheet_link_tag "application"`, `app/assets/config/manifest.js` written). No `solid_cache`,
`solid_queue`, `solid_cable`, `kamal` or `thruster` line remains. *Intended* (maintainer, 2026-12-13, [#48](https://github.com/gabrieletassoni/thecore_generators/issues/48)): `gem "thecore_generators", "~> 3.19", group: :development`.

**GEN-063 Rails 8 defaults removed.** Given the same run, then there is no root `Dockerfile`,
`bin/docker-entrypoint`, `bin/thrust` or `config/deploy.yml`; the production section of
`database.yml` is the single primary database; the Solid Queue puma plugin lines and `.dockerignore`'s
Kamal lines are removed; `vendor/submodules/.keep` and `vendor/external/.keep` exist with their
explanatory text.

**GEN-064 Boot pieces written before anything boots.** Given the same run, then it writes
`config/initializers/00_devise_orm.rb` (`require "devise/orm/active_record"`), the empty
`app/models/ability.rb` (`include CanCan::Ability`, `def initialize(user); end`),
`app/channels/application_cable/connection.rb` and `channel.rb` (kept if present) and
`config/cable.yml` with `development: adapter: async`, `test: adapter: test`,
`production: adapter: solid_cable, polling_interval: 0.1.seconds, message_retention: 1.day`
(byte-identical to thecore_backend_commons' installer template).

**GEN-065 Samples from thecore.** *Today*: Given `THECORE_SAMPLES_SOURCE` unset or blank, then it fetches,
with `force: true`, from `https://raw.githubusercontent.com/gabrieletassoni/thecore/master/samples/`:
`.devcontainer/` `devcontainer.json`, `docker-compose.yml`, `Dockerfile`, `create-db-user.sql`,
`link-host-home.sh`, `check-plugins.sh`, `heal-stale-containers.sh`, `github-accounts.sh`,
`docker-socket-gid.sh`, `.gitignore`, `ldap-users.ldif` (the five `.sh` set to `0755`), then
`.gitlab-ci.yml`, `.github/workflows/ci.yml`, `.github/workflows/security.yml`,
`script/security_summary.rb`, `test/script/security_summary_test.rb`,
`test/application_system_test_case.rb`, `test/system/sign_in_test.rb`, `CLAUDE.md`, `AGENTS.md`,
`docs/agents/{issue-tracker,triage-labels,domain}.md`. A non-http value is a local directory; a
failed fetch aborts with `Failed to fetch <file> from <source> (<class>: <message>) -- aborting the app template. Set THECORE_SAMPLES_SOURCE to override the source.` *Intended* (maintainer, 2026-12-13, [#46](https://github.com/gabrieletassoni/thecore_generators/issues/46)): samples come from a thecore tag pinned in the template; a trailing `/` on `THECORE_SAMPLES_SOURCE` is stripped.

**GEN-066 Ignore files.** Given the same run, then `.devcontainer/.gitignore` is `/.env` (the
per-host docker socket gid), and the template writes no root `.gitignore`: with `--skip-git` (as
the extension runs it) the app has none until the caller writes one (the extension's lists
`config/master.key`, `.env`, `.env.*`), without it Rails' own is kept.

**GEN-067 Tests never touch development data.** Given `test/test_helper.rb`, then right after
`ENV["RAILS_ENV"] ||= "test"` it inserts a block that, when `DATABASE_URL` is set (any scheme),
replaces its path with `/myapp_test`; skipped when `--skip-test` wrote no helper.

**GEN-068 Asset pipeline warning.** Given a `rails new` whose Gemfile has no `propshaft` line and
`--asset-pipeline` other than `sprockets`, then a yellow warning says the template assumes
`--asset-pipeline=sprockets` (read only).

**GEN-069 Non-interactive switches.** *Today*: Given `THECORE_APP_TEMPLATE_NON_INTERACTIVE=1` and no
`THECORE_APP_TEMPLATE_RUN_INSTALLERS`, then it aborts with
`THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_RUN_INSTALLERS is not -- set it to "true" or "false" …`,
exit 1; with `RUN_INSTALLERS=maybe` it aborts with
`THECORE_APP_TEMPLATE_RUN_INSTALLERS must be "true" or "false", got "maybe".`, exit 1; `true`/`false`
(any case, stripped) decide without a prompt. In both abort cases every earlier write is already on
disk. Without the first variable it asks
`Run \`bundle install\` and the standard installer generators (…) now? (y/n)`. *Intended* (maintainer, 2026-12-13, [#47](https://github.com/gabrieletassoni/thecore_generators/issues/47)): the two variables are checked (and the question asked) before any write.

**GEN-070 Installer chain.** Given installers on, then after the bundle it runs, aborting on the
first failure: `bundle install`, `devise:install --orm=active_record`, a commented
`# mount RailsAdmin::Engine -- already mounted by thecore_ui_rails_admin's own engine routes …` route
then `rails_admin:install app --asset=sprockets`, `active_storage:install`, `action_text:install`,
`bundle install`, `action_mailbox:install`, `erd:install`, `thecore_backend_commons:install`,
`thecore_background_jobs:install` (read only; the opt-in S3 test runs it).

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (thecore_generators#31, 2026-12-06) per thecore ADR 0014, and re-checked in the
2026-12-13 draft: the drafted seams add no guard. `Bundler::LockfileParser` and `Gem.loaded_specs`
come with Ruby/Bundler, not with a gem; the App template's `File.exist?` checks are on files of the
app being generated, not on constants.

The gem's own code (`lib/thecore_generators/`, `lib/generators/thecore/**/*.rb`, `lib/tasks/`) has
one such guard, the rubocop probe below; otherwise it only reads and writes files of the app or ATOM
it runs in (the host's `Gemfile.lock` is read as data, a host contract). Names like
`RailsAdmin::`, `Api::`, `CanCan::Ability` or `Devise` appear only as text in the files it
generates (`templates/*.tt`, `lib/templates/app_template.rb`, the heredocs of `AtomGenerator`), which
run in that app or ATOM, not here.

| guard | seam | kind | action |
| --- | --- | --- | --- |
| Test-only Gemfile entries `model_driven_api` and `thecore_ui_rails_admin`, booted by the Dummy app (with Devise, CanCanCan, `User`, `Ability`, a `config.assets` stub) for `model_generator_default_concern_behavior_test.rb` | Model and migration hook | A | deleted with that test: it proved the default `json_attrs` and RailsAdmin navigation those two gems register through `ThecoreBackendCommons::DefaultModuleRegistry`, their behaviour, which belongs in their own Behaviour inventories. This gem's part (no concern file by default, the concern templates) stays covered by `model_generator_test.rb` |
| `Gem.loaded_specs.fetch("thecore_backend_commons")` in `app_template_test.rb` (the App template's `cable.yml` compared with that gem's installer template) | App template | A | the comparison reads the template from thecore_backend_commons' `release/3` on GitHub instead of the bundled gem |
| `Bundler.default_lockfile` resolving `thecore_backend_commons` in the `--with` end-to-end test of `atom_generator_test.rb` | ATOM generator | C | the host's `Gemfile.lock` is a host contract: the test writes the fixture host lockfile (`write_host_lockfile!`, thecore_backend_commons 3.16.0) instead of reading this suite's bundle |
| `lib/generators/thecore/atom/atom_generator.rb` `Gem.loaded_specs.key?` for `rubocop` and `rubocop-rails` (`autocorrect_lint`: `rubocop -A` on the new ATOM, or a "run `rubocop -A` before the first push" note) | ATOM generator | C | host contract: the host app's bundle may or may not carry rubocop. Both cases are tested (`atom_generator_test.rb`: the end-to-end runs with this suite's pinned rubocop, and `Gem.loaded_specs` stubbed empty); the suite's rubocop 1.93.0 / rubocop-rails 2.38.0 are dev/test Gemfile entries, never runtime dependencies |
