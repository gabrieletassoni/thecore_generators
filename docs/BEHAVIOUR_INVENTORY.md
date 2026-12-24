# Behaviour inventory: thecore_generators

- **ATOM**: thecore_generators, release line 3 (3.24.1)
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
`workspace_context.rb`, `host_bundle.rb`, `atom_aware.rb` and `tty_detection.rb` are internal to the
model hook (also used by the action generators, the ATOM generator and check_practices);
`companion_files.rb` and `action_companion.rb` are internal to [Action
generators](#action-generators); `repo_files.rb` (and `repo_files/`) and `line_rubocop.rb` are internal to [ATOM
generator](#atom-generator) and [App template](#app-template), `app_template_settings.rb` to [App
template](#app-template), `exe/thecore-atom` to [ATOM generator](#atom-generator); `lib/tasks/thecore_generators_tasks.rake` and
`lib/thecore_generators/check_practices.rb` and `reloadable_extensions.rb` are [check_practices](#check_practices);
`lib/templates/app_template.rb` is [App template](#app-template). The gem has no `app/`, no
routes, no jobs and nothing that runs in production.

**What hosts load, and when.** Hosts bundle the gem only in `group :development`, so production
and test never load it. In development `Bundler.require` loads the Railtie at boot: from then on
`rails generate model`/`migration` resolve to `thecore:model`/`thecore:migration`, and
`rails thecore:check_practices` exists. The `thecore:*` generators are discovered only when
`rails generate` runs. The App template and `thecore-atom` run outside any app, from the installed gem
(`rails new -m "$(dirname "$(gem which thecore_generators)")/templates/app_template.rb"`, GEN-065,
GEN-075), never from a URL.

**Callers** (updated for 3.24.0, #57).

- Host apps bundle it in `:development` only, `gem "thecore_generators", "~> 3.24"` in a Workspace (an
  older pin, e.g. `~> 3.2`, also takes 3.24; a lock below 3.24.0 looks for ATOMs in `vendor/submodules`:
  `bundle update thecore_generators`). An app that doesn't bundle it has ActiveRecord's own
  `rails g model`.
- ATOMs: none depends on it (no gemspec or Gemfile names it); thecore_backend_commons and
  thecore_ui_rails_admin only mention it in comments (the Dummy app pieces it writes).
- `thecore_devcontainer`: the dev image installs an exact version of this gem, with the rubocop and
  rubocop-rails `RepoFiles::RUBOCOP_VERSION`/`RUBOCOP_RAILS_VERSION` name; its Workspace tool runs the App
  template (`thecore-workspace add-app --new`: every `THECORE_APP_TEMPLATE_*` switch set, the licence
  included) and `thecore-atom` (`add-atom --new`) from it.
- `thecore_code_extension`: Create App and Create ATOM run `thecore-workspace`; the model, migration and
  action commands run `bundle install && rails g model|migration|thecore:<kind>_action … [--atom=<atom>] --non-interactive`
  in a host app's root; Check Practices runs `rails thecore:check_practices -- --json[ --atom=<atom>][ --fix]`
  and parses the `violations` array (`file`, `message`, `severity`, `fixable`). Its guard adds
  `gem "thecore_generators", "~> 3.24"` to the app's development group when missing. Every other command
  treats a zero exit status as success.
- The ATOM CI line runs `lib/thecore_generators/reloadable_extensions.rb` alone (GEN-073).

**Probes.** Values below come from probes on 2026-12-13 against 3.20.0 with the bundle CI
resolves (rails 8.1.4.1, thor 1.5.0, rubocop 1.93.0, rubocop-rails 2.38.0): `bin/rails generate`
in scratch copies of the Dummy app (a host app shape with `bin/rails`), in-process
`Generator.start` calls from a script booting the Dummy app, `Thecore::CheckPractices.run`
read-only on eleven host apps, `thecore:atom` end to end (in a destination with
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
`addMigration.js` (always `--non-interactive`, `--atom=NAME` in ATOM context), developers in a host app.

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-001 | host contract | confirmed | `test/generators/thecore/generator_hook_test.rb` |
| GEN-002 | other | confirmed | `test/generators/thecore/generator_hook_test.rb`, `migration_generator_test.rb` |
| GEN-003 | host contract | confirmed | `test/generators/thecore/model_generator_test.rb` |
| GEN-004 | host contract | confirmed | `test/generators/thecore/model_generator_test.rb` |
| GEN-005 | other | confirmed | `test/generators/thecore/model_generator_test.rb` |
| GEN-006 | host contract | confirmed | `test/generators/thecore/model_generator_test.rb`, `migration_generator_test.rb`, `workspace_context_test.rb` |
| GEN-007 | host contract | confirmed | `test/generators/thecore/model_generator_test.rb`, `migration_generator_test.rb`, `workspace_context_test.rb` |
| GEN-008 | host contract | confirmed | `test/generators/thecore/workspace_context_test.rb` |
| GEN-009 | host contract | confirmed | `test/generators/thecore/exit_status_test.rb` |
| GEN-010 | security | confirmed | `test/generators/thecore/cli_options_test.rb` |
| GEN-011 | data integrity | confirmed | `test/generators/thecore/workspace_context_test.rb` |
| GEN-074 | host contract | confirmed | `test/generators/thecore/workspace_layout_test.rb` |
| GEN-079 | host contract | confirmed | `test/generators/thecore/workspace_layout_test.rb`, `cli_options_test.rb` |
| GEN-012 | other | confirmed | `test/generators/thecore/generator_hook_test.rb` |
| GEN-013 | other | confirmed | `test/generators/thecore/migration_generator_test.rb` |
| GEN-014 | host contract | confirmed | `test/generators/thecore/cli_options_test.rb` |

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
is `module Bar` nested in `module Api` with `cattr_accessor :json_attrs` and
`self.json_attrs = ::ModelDrivenApi.smart_merge (json_attrs || {}), {}`,
`app/models/concerns/rails_admin/bar.rb` is `module Bar` nested in `module RailsAdmin` with
`navigation_label I18n.t('admin.registries.label')` and `navigation_icon 'fa fa-file'`, and
`app/models/bar.rb` reads `class Bar < ApplicationRecord` / `  include Api::Bar` /
`  include RailsAdmin::Bar` / an empty line / `  belongs_to :foo`. Each flag alone writes only its own file and
line. Nested, and commented, since 3.24.0 (GEN-084).

**GEN-005 Namespaced model with concern flags.** Given the same app, when `bin/rails g model
Admin::Widget name:string --with-api-concern --with-admin-concern`, then
`app/models/concerns/api/admin/widget.rb` (`Api::Admin::Widget`) and
`app/models/concerns/rails_admin/admin/widget.rb` (`RailsAdmin::Admin::Widget`) are created
and `app/models/admin/widget.rb` reads `class Widget < ApplicationRecord` / `  include Api::Admin::Widget` /
`  include RailsAdmin::Admin::Widget`, nested in `module Admin`, exit 0. When an `Admin` model exists (a
class), the compact `class Admin::Widget` stays: reopening it as a module would stop the boot. Fixed in 3.21.0
(#33): before it, the include anchor was the last name segment (`class Widget <`), so no include was
written and Thor printed `File unchanged!`.

**GEN-006 ATOM placement from the working directory.** Given a host app at `<ws>/apps/host` of a
Thecore Workspace and `<ws>/atoms/acme/acme.gemspec`, when `rails g model Inside name:string` runs
for the host from `<ws>/atoms/acme`, then the model, migration, test and fixture are written under
`<ws>/atoms/acme/` (`app/models/inside.rb`, `db/migrate/<ts>_create_insides.rb`, …) and nothing under
the host app's `app/` or `db/`. A standalone `rails g migration` from there writes into
`<ws>/atoms/acme/db/migrate/`. Since 3.24.0 (#57) the ATOMs are the Workspace's `atoms/`, never
`vendor/submodules`.

**GEN-007 --atom places from anywhere.** Given the same ATOM, when `bin/rails g model Thing
name:string --atom=acme` runs from the host root, then `<ws>/atoms/acme/app/models/thing.rb`,
`<ws>/atoms/acme/db/migrate/<ts>_create_things.rb` and its test and fixture are written,
nothing in the host; a blank `--atom=` is the same as no `--atom`.

**GEN-008 The gemspec makes an ATOM.** Given `<ws>/atoms/my-atom/` holding `my_atom.gemspec`,
then it is a valid ATOM (the dash-to-underscore name is accepted); a directory with neither
`<dir>.gemspec` nor the underscore variant is not. `all_atom_dirs` lists valid ATOMs alphabetically
and `[]` without `<ws>/atoms/` or outside a Workspace.

**GEN-009 Invalid ATOM targets are refused, with exit 1.** Given `<ws>/atoms/nogem/` with
no gemspec, when `bin/rails g model Thing2 --atom=nogem` (or `g migration`), then it prints
`No ATOM named 'nogem' found at <ws>/atoms/nogem (expected a nogem.gemspec or nogem.gemspec inside it).`,
writes nothing and exits 1; run from inside `<ws>/atoms/nogem` without `--atom`, it prints
`<ws>/atoms/nogem is under the Workspace's atoms/ but has no gemspec - not a valid Thecore ATOM.`,
writes nothing, exit 1. The first message ends with `No ATOM worktree at <ws>/worktrees/nogem either.`
(GEN-079). Fixed in 3.21.0 (#32): before it, every guard error exited 0.

**GEN-010 --atom takes only a plain ATOM name.** Given the same app, when `bin/rails g model Thing3
--atom=../outside` (even with `<ws>/outside/outside.gemspec` there), then it prints
`No ATOM named '../outside' found at <ws>/atoms/../outside (expected a ../outside.gemspec or ../outside.gemspec inside it).`,
writes nothing and exits 1. Only names matching `/\A[a-zA-Z0-9][\w.-]*\z/` resolve (`thecore-example-overrides`
does; `../x`, `a/b`, `.hidden`, `/abs` don't), in every generator and in `thecore:check_practices -- --atom=`.
Fixed in 3.21.0 (#34): before it, a path reaching a matching `<basename>.gemspec` was accepted as the target.

**GEN-011 An enclosing ATOM is never a target.** Given an `app_root` that itself sits inside some
`atoms/<x>/` tree (an ATOM's own Dummy app, a gem's test tmp dir), when the working directory
resolves to that enclosing `<x>`, which is not an ATOM of `app_root`'s own Workspace, then it is
ignored and files stay under `app_root`; a working-directory ATOM equal to `app_root` is still used.

**GEN-074 ATOMs are the Workspace's atoms/.** Given a host app at `<ws>/apps/<app>` or
`<ws>/worktrees/<name>`, then its ATOMs are `<ws>/atoms/<atom>` (`WorkspaceContext.atoms_dir`); any
other app root has none. Given an app outside a Workspace, when `--atom=sample_atom`, then it aborts
with `No ATOM named 'sample_atom': <app> is not a host app of a Thecore Workspace (<workspace>/apps/<app> or <workspace>/worktrees/<name>), so there is no atoms/ folder.`
New in 3.24.0 (#57): before it, ATOMs were `<app>/vendor/submodules/<atom>`.

**GEN-079 An ATOM's worktree is a target too.** Given `<ws>/worktrees/my_atom-42/` (a git worktree of the
ATOM, named after its ticket) with one gemspec, `my_atom.gemspec`, and no `config/application.rb`, when
`--atom=my_atom-42` (and no valid `<ws>/atoms/my_atom-42`), or when the working directory is inside it, then
the files land there, not in `<ws>/atoms/my_atom`. The gem's name comes from the gemspec, not the folder:
an inverse association is registered in `my_atom.model_concerns`, and a target model is looked up in the
worktree before the `atoms/` checkout. An app's worktree is never an ATOM. Worktrees are targets only when
named or entered: `all_atom_dirs` and check_practices' default scan never list them. New in 3.24.0 (#57).

**GEN-012 Everything else is ActiveRecord's.** Given any attribute syntax ActiveRecord accepts,
then the model, migration and test code is what ActiveRecord's own templates write (the hook calls
`super`): the line's form (GEN-084) and an unresolved fixture commented out (GEN-085) are the only differences; `rails g model Rec note:string --no-migration` writes no migration.

**GEN-013 Migration placement.** Given the ATOM `acme`, when `rails g migration AddBarToFoo
bar:string --atom=acme`, then the migration lands in `<ws>/atoms/acme/db/migrate/`
(`db_migrate_path` override), otherwise in the app's `db/migrate`.

**GEN-014 Unknown options are ignored.** Given the same app, when `bin/rails g model Foo2
name:string --bogus-flag --non-interactive`, then `app/models/foo2.rb` and its migration are
created without any warning, exit 0. The three action generators declare `--non-interactive`
(boolean, "Accepted for scripted callers; this generator never prompts"), so
`bin/rails g thecore:root_action probe_x --non-interactive` generates the action. Fixed in 3.21.0
(#34): before it, the action generators didn't declare the flag the VS Code extension passes them.

## Association wiring

`Thecore::Generators::AssociationWiring` (`lib/generators/thecore/association_wiring.rb`, ADR 0003),
included by both the model and the migration generator and called after `create_migration_file`:
for each `references`/`belongs_to` attribute it writes the inverse association into
`config/initializers/concern_<target>.rb` (module `<Owner>Concern<Target>`, GEN-082) of the invoking app or ATOM and
registers `<Target>.include <Owner>Concern<Target>` in the `<name>.model_concerns` initializer of the app's
class or the ATOM's engine (since 3.23.0; thecore ADR 0020). Polymorphic
references and targets found nowhere are not wired (#35).
Its `--non-interactive` option and the TTY check decide whether it asks the cardinality. Callers:
the extension's `addModel.js`/`addMigration.js` (always `--non-interactive`); no host or ATOM
calls the module directly. Probed by `bin/rails g` in a scratch host (non-interactive, stdin
`/dev/null`); the interactive prompt is tested with a stubbed TTY.

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-015 | host contract | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-016 | data integrity | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-017 | other | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-018 | host contract | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-019 | host contract | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-020 | host contract | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-021 | host contract | confirmed | `test/generators/thecore/workspace_context_test.rb` |
| GEN-022 | other | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-023 | other | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-082 | host contract | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-083 | host contract | confirmed | `test/generators/thecore/association_wiring_test.rb` |
| GEN-084 | host contract | confirmed | `test/generators/thecore/generated_lint_test.rb`, `test/templates/app_template_test.rb` (S3) |
| GEN-085 | host contract | confirmed | `test/generators/thecore/model_fixture_test.rb`, `test/templates/app_template_test.rb` (S3) |

**GEN-015 The inverse side is written into a generator-owned concern.** Given an app with
`app/models/foo.rb`, when `bin/rails g model Bar foo:references` (non-interactive), then it creates
`config/initializers/concern_foo.rb`: `# frozen_string_literal: true`, the `HEADER_COMMENT` ("This file is maintained by
thecore_generators … Do not hand-edit the generated section …"), then `module MainAppConcernFoo` /
`extend ActiveSupport::Concern` / `included do` / `has_many :bars` / `end`; at the end of the class in
`config/application.rb` it adds `initializer 'main_app.model_concerns', after:
'thecore_backend_commons.default_modules' do |app|` with an `app.config.to_prepare do` block holding
`Foo.include MainAppConcernFoo`, and a comment that says why; a class without a comment gets one (GEN-084). `after_initialize.rb` is not touched. Changed in
3.23.0 (private ticket 7868): before it, the registration went into `after_initialize.rb`.

**GEN-016 Later references add lines, never duplicates.** Given that concern, when
`bin/rails g model Baz foo:references`, then `    has_many :bazs` is inserted right after
`included do` (newest first, above `has_many :bars`) and `config/application.rb` keeps a single
`Foo.include MainAppConcernFoo`; re-running a generator whose line is already there prints
`skip  config/initializers/concern_foo.rb already has \`has_many :bars\`` and writes nothing.

**GEN-017 The owning name comes from the table.** Given the same app, when
`bin/rails g migration AddFooToQux foo:references`, then `    has_many :quxes` is added to
`MainAppConcernFoo` (table name from the migration name); `owner:belongs_to` is wired like `references`
(`MainAppConcernOwner`, when `Owner` exists); `bin/rails g model Comment foo:references` wires it through the
model generator's own migration. With `--no-migration` (`bin/rails g model Rec2 foo:references
--no-migration`) nothing is wired.

**GEN-018 Cardinality defaults to has_many without a TTY.** Given `--non-interactive`, or stdin or
stdout not a TTY, when a reference is generated, then no question is asked and the line is
`has_many :<owning table>`. With both a TTY and no flag it asks
`Inverse association on Foo for this reference (has_many/has_one/skip)?` (default `has_many`,
limited to the three answers): `has_one` writes `has_one :<owning table singular>`, `skip` writes no
concern and no registration.

**GEN-019 A reference never breaks the next boot.** Given the same app, when
`bin/rails g model Comment commentable:references{polymorphic}`, then no concern and no registration
are written and it prints `skip  commentable is polymorphic: write the inverse association by hand on each owner model, e.g. \`has_many :comments, as: :commentable\``;
when `bin/rails g migration AddOwnerToQux owner:belongs_to` and no `app/models/owner.rb` exists in the
app or any ATOM, then nothing is written and it prints
`skip  Owner is not in app/models of this app or of any ATOM: nothing written. Once it exists, add \`has_many :quxes\` to it (or run this generator again)`
(yellow), without asking the cardinality. Fixed in 3.21.0 (#35): before it, both wrote
`<Target>.send(:include, Concern<Target>)` and the next `bin/rails` command aborted with
`uninitialized constant <Target> (NameError)`.

**GEN-020 The concern lives where the generator ran.** Given a reference whose target model lives
in another ATOM or the host app, then the concern and registration are still written in the
invoking app or ATOM, no gemspec or Gemfile is edited, and a yellow `dependency` status says
`Cross-boundary reference: <Target> lives in <target>, but the generated concern was written into <own> …`
followed by one hint: `Add a gem dependency in this ATOM's gemspec, e.g.: spec.add_dependency "<atom>"`
(ATOM to ATOM, `, "~> X.Y"` since 3.24.0), `Add a Gemfile dependency in the host app, e.g.: gem "<atom>", "~> X.Y" (thecore-workspace link <atom> tries it from the Workspace's checkout until it is published)`
(host to ATOM, since 3.24.0; before it a `path: "vendor/submodules/<atom>"` gem) or `The target model lives in the host app; confirm this ATOM is meant to reference host-app code directly …`
(ATOM to host). A target in the same app or ATOM logs nothing; a target found nowhere is GEN-019.
Fixed in 3.21.0 (#35): before it, a target found nowhere was wired with no status line.

**GEN-021 Where the target is looked up.** Given `model_root_for(class_name: "Foo", app_root:)`,
then it returns the app root when `app/models/foo.rb` exists there, else the ATOM being generated into
(`atom_dir:`, GEN-079) when it exists there, else the first valid ATOM
(alphabetically) whose `app/models/foo.rb` exists, else `nil`.

**GEN-022 Registration at boot and after every reload.** Given a wired reference, then the concern is
included at boot, after thecore_backend_commons' default modules, and again into the fresh `Foo` of
every development code reload; a registration already in `after_initialize.rb` (written by an older
release) is left as it is and not repeated, although GEN-072 reports the ones in
`config.after_initialize`. Changed in 3.23.0 (private ticket 7868): from `config/initializers` the target loaded
before every gem's default modules were registered.

**GEN-023 Where the registration goes.** Given a `*.model_concerns` initializer with a `to_prepare`
block, however it is written, then the registration is the block's first line, and a second target
reuses it. Given an ATOM, then the class is the one in `lib/**/engine.rb` and the initializer is
`<atom>.model_concerns`. Given no `Rails::Application` or `Rails::Engine` class, or a class or a block
written on one line, then the concern is still written and a `skip` status line gives the reason and
the line to add by hand.

**GEN-082 An app and its ATOMs can each extend the same model.** Given an app and an ATOM, or two
ATOMs, that each reference `Vehicle`, then the app boots, and reloads, with every association. The
concern's module is `<Owner>Concern<Target>` (`ConcernModule`): the owner is `MainApp` in a host app,
whatever its name or folder, and the camelized gem name (the gemspec's, not the folder's; any run of
other characters is a word break) in an ATOM; the target is the model's class without `::`. So
`MainAppConcernVehicle`, `VehicleRegistryConcernVehicle` (gem `vehicle_registry`),
`FuelCardsConcernRegistryVehicle` (gem `fuel_cards`, model `Registry::Vehicle`). `Concern` between the
two keeps `vehicle` + `RegistryPost` apart from `vehicle_registry` + `Post`. The file stays
`config/initializers/concern_<target>.rb`: each app or ATOM loads its own by full path. Changed in 3.24.0
(#57): before it, the module was `Concern<Target>` for every owner, and the second one stopped the boot
with `ActiveSupport::Concern::MultipleIncludedBlocks`; a namespaced target gave
`ConcernRegistry::Vehicle`, a `NameError` at boot.

**GEN-083 An existing concern file keeps its module.** Given a `concern_<target>.rb` that defines
`ConcernFoo` (written before 3.24.0), or any other module with an `included do` block, nested or renamed
by hand, then a new association is added to that module, its registration is not repeated, and a missing
one names that module: nothing to migrate. Given a file with no such block, nothing is written nor registered, and a yellow
`skip` status names the association to add by hand. Since 3.24.0 (#57): before it, the registration
always named `Concern<Target>`, defined or not.

**GEN-084 Generated files pass the line's cops as they are.** Given any Ruby file the action, model and
migration generators write, in an app or an ATOM, then the ATOM CI line's rubocop finds nothing in it, with no
`rubocop -A` first: frozen string literal, single quotes, nested modules, a documentation comment on every
class and module (a model's holds a `TODO` to fill in), no empty `else`. Migrations keep Rails' own form: the
line excludes `db/`. Since 3.24.0 (#57): before it, `Style/EmptyElse` in the root and collection actions and
`Style/Documentation` in models and concerns were left even after `rubocop -A`. The files a generator only
edits count too: a new app and a new ATOM pass, whole, after each generator. The class that receives the first
`model_concerns` registration has a comment and no empty first line: `thecore:atom` writes the engine's, and
an `engine.rb` or `config/application.rb` without one, as older ones are, gets it with the registration.

**GEN-085 A fixture that can't load yet is commented out.** Given an app with no `test/fixtures/vehicles.yml`
defining `one` and `two` (typically because `Vehicle` is an ATOM's), when `bin/rails g model Stop
vehicle:references`, then `test/fixtures/stops.yml` has its two records commented out under a comment that
names the file to write before uncommenting them, a yellow `fixture` status says the same, and the app's
suite passes. Given those records, a polymorphic reference or one to the model itself, the fixture is Rails'
own. Since 3.24.0 (#57): before it, the records pointed at missing ones and every test of the app failed with
"Foreign key violations found in your fixture data".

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
| GEN-024 | host contract | confirmed | `test/generators/thecore/root_action_generator_test.rb` |
| GEN-025 | host contract | confirmed | `test/generators/thecore/member_action_generator_test.rb`, `collection_action_generator_test.rb` |
| GEN-026 | host contract | confirmed | `test/generators/thecore/root_action_generator_test.rb`, `member_action_generator_test.rb`, `collection_action_generator_test.rb` |
| GEN-027 | host contract | confirmed | `test/generators/thecore/exit_status_test.rb` |
| GEN-028 | other | confirmed | `test/generators/thecore/action_locale_entries_test.rb` |
| GEN-029 | other | confirmed | `test/generators/thecore/action_locale_entries_test.rb` |
| GEN-030 | other | confirmed | `test/generators/thecore/root_action_generator_test.rb`, `member_action_generator_test.rb`, `collection_action_generator_test.rb` |
| GEN-031 | data integrity | confirmed | `test/generators/thecore/action_locale_entries_test.rb` |
| GEN-032 | data integrity | confirmed | `test/generators/thecore/action_locale_entries_test.rb` |
| GEN-033 | data integrity | confirmed | `test/generators/thecore/action_locale_entries_test.rb` |
| GEN-034 | security | confirmed | `test/generators/thecore/action_targets_test.rb` |
| GEN-035 | host contract | confirmed | `test/generators/thecore/action_targets_test.rb` |
| GEN-081 | host contract | confirmed | `test/generators/thecore/action_visibility_test.rb`, `test/templates/app_template_test.rb` |

**GEN-024 Root action in the host app.** Given a host app with no `after_initialize.rb`,
`assets.rb` or locale file other than `multi.yml`/`empty.yml`, when
`thecore:root_action hello_world`, then it creates `config/root_actions/hello_world.rb`
(`RailsAdmin::Config::Actions.add_action 'hello_world', :base, :root do`, `show_in_sidebar true`,
`show_in_navigation false`, `breadcrumb_parent [nil]`, no visibility option (GEN-081), `member false`,
`collection false`, `link_icon 'fas fa-file'`, `http_methods [:get]`, a JSON branch that
broadcasts `{ topic: :hello_world, status: 200, message: 'Hello World!' }` on `'messages'` and
renders `{ message: 'Hello World!' }`; any other format renders the view, with no `else`), `app/views/rails_admin/main/hello_world.html.erb`,
`app/assets/javascripts/rails_admin/actions/hello_world.js`,
`app/assets/stylesheets/rails_admin/actions/hello_world.scss`, `after_initialize.rb` with
`    require Rails.root.join('config/root_actions/hello_world').to_s`, `assets.rb` (a comment, then
`Rails.application.config.assets.precompile += %w[rails_admin/actions/hello_world.js rails_admin/actions/hello_world.css]`,
one file per line when longer than 120 columns)
and the locale entries (GEN-031).

**GEN-025 Member and collection actions.** Given the same app, when
`thecore:member_action approve`, then `config/member_actions/approve.rb` has
`add_action 'approve', :base, :member`, `http_methods [:get, :patch]`, a PATCH form branch that
flashes `I18n.t('Successfully clicked on sample action')` and redirects to the index, and an XHR GET
branch rendering `{ message: 'Hello from approve' }`; its view has a `form_with(url: approve_path,
html: { method: :patch })` and a button with `data-url="<%= rails_admin.approve_path %>"`.
`thecore:collection_action export_all` writes `config/collection_actions/export_all.rb` with
`add_action 'export_all', :base, :collection` and no sidebar/navigation/breadcrumb overrides, and
companions byte-identical to the root action's.

**GEN-026 ATOM placement.** Given `<ws>/atoms/acme/acme.gemspec`, when
`thecore:member_action approve --atom=acme` (or from inside the ATOM), then it writes
`<ws>/atoms/acme/lib/member_actions/approve.rb`, the view/JS/SCSS under the ATOM's `app/`,
`config/initializers/after_initialize.rb` with `        require 'member_actions/approve'`, the
ATOM's `assets.rb`, and, the ATOM having no locale file, `config/locales/en.yml` and `it.yml`
(`en:` / `it:` plus the entry). Nothing is written in the host.

**GEN-027 Name validation.** Given the same app, when the name is `9x`, `CamelName`, `ns/thing`
or `Bad-Name`, then it prints `'9x' is not a valid root action name - use snake_case, starting with
a lowercase letter or underscore (a leading digit would make the generated \`topic: :9x\` symbol
invalid Ruby).` (with the kind's wording: `member action`, `collection action`), writes nothing and
exits 1; `_x` is accepted (`config/root_actions/_x.rb`). Fixed in 3.21.0 (#32): before it, the
refusal exited 0.

**GEN-028 Re-running is idempotent.** Given `hello_world` already generated, when
`thecore:root_action hello_world` again, then the four files are `identical`, and the output says
`skip  config/initializers/after_initialize.rb already requires it` and
`skip  config/initializers/assets.rb already has the precompile line`; every locale file stays
byte-identical, with no `reformatted` line. Fixed in 3.21.0 (#37): before it, the locale entry was
rewritten with the same value.

**GEN-029 Locale entry shape and target files.** Given locale files, when an action `hello_world`
is generated, then every `config/locales/*.yml` gets
`<locale>.admin.actions.hello_world = { menu: "Hello World", title: "Hello World", breadcrumb: "Hello World" }`
(title: the name split on `_` and capitalised) under each top-level key that is a locale (a code
like `en`, `it`, `pt-BR`, or one of `I18n.available_locales`): `devise.en.yml` → `en`, `fr.yml`
holding `fr:` → `fr`; an empty file takes the locale its name ends with (`pt-BR.yml` → `pt-BR`).
With no `*.yml` at all, `en.yml` and `it.yml` are created first. Fixed in 3.21.0 (#37): before it,
a file without exactly one top-level key got a key named after the file.

**GEN-030 Missing after_initialize.rb and assets.rb are created.** Given neither file, then
`after_initialize.rb` is created from a skeleton and `assets.rb` from a comment, both passing the line's
cops (GEN-084), before their lines are added; existing files only get the line appended or inserted, in
their own indentation. A line there in the form earlier releases wrote, or in the one `rubocop -A` turned it
into, is not added again, and `check_practices` doesn't report it missing. Since 3.24.0 (#57): before it, a
re-run after `rubocop -A` duplicated both lines.

**GEN-031 Only files that need the entry are rewritten.** Given `config/locales/it.yml` already
holding `it.admin.actions.hello_world` (with comments and a custom `menu: "Ciao Mondo"`) and `en.yml`
with comment lines and `  hello: "Hello world"`, when `thecore:root_action hello_world`, then
`it.yml` stays byte-identical and `en.yml` becomes `---` / `en:` / `  hello: Hello world` /
`  admin:` / `    actions:` / `      hello_world:` / `        menu: Hello World` /
`        title: Hello World` / `        breadcrumb: Hello World`, comments gone, with
`reformatted  config/locales/en.yml: rewritten as plain YAML (comments, quoting and layout are not kept)`.
Fixed in 3.21.0 (#37): before it, every locale file was re-dumped, also the ones already holding the
entry, without a word.

**GEN-032 Files without a locale are left alone.** Given `multi.yml` = `en:` `a: 1`, `it:` `a: 2`,
an empty `empty.yml` and `settings.yml` = `defaults:` `x: 1`, when `thecore:root_action hello_world`,
then `multi.yml` gets the entry under `en` and under `it`, and `empty.yml` and `settings.yml` stay
as they are, with `skip  config/locales/empty.yml: no locale key, and its name is not a locale: add the entry by hand if it holds translations`
and `skip  config/locales/settings.yml: no locale key: …`. Fixed in 3.21.0 (#37): before it,
`multi.yml` gained a `multi:` key and `empty.yml` an `empty:` key, neither a locale.

**GEN-033 An unloadable locale file is skipped.** Given `it.yml` containing
`hello: &h "Ciao"` / `hi: *h` and `en.yml` with a date value (`d: 2026-01-01`), when
`thecore:member_action do_it`, then the action and its companions are written, the other locale
files get the entry, and the two files stay untouched with
`skip  config/locales/it.yml can't be loaded as plain YAML (Psych::AliasesNotEnabled): add it.admin.actions.do_it by hand`
(`Psych::DisallowedClass` for the date), exit 0. Fixed in 3.21.0 (#38): before it, the run stopped
with `Psych::AliasesNotEnabled` / `Psych::DisallowedClass` (exit 1) half-way.

**GEN-034 Starter JS renders server text as text.** Given the generated JS, then the response
`message` (and the Action Cable `data["message"]` for topic `<name>`) is assigned to
`document.getElementById('<name>-response').textContent`; the handler is attached on `turbo:load`,
subscribes once to `ActivityLogChannel` through `App.cable`, and reads the URL from the button's
`data-url`. Fixed in 3.21.0 (#39): before it, the three templates assigned it to `innerHTML`
(existing generated files are not touched).

**GEN-035 Actions only in ATOMs that bring RailsAdmin.** Given an ATOM whose gemspec depends neither
on `thecore_ui_rails_admin` nor on a gem the host's lock (GEN-055's) resolves to it, when
`thecore:root_action ping --atom=plain_atom` (or member/collection), then it prints
`plain_atom doesn't depend on thecore_ui_rails_admin, which a RailsAdmin action needs at boot (RailsAdmin and the asset pipeline): add \`spec.add_dependency "thecore_ui_rails_admin"\` to <atom>/plain_atom.gemspec (or create the ATOM with --with=thecore_ui_rails_admin) first.`,
writes nothing and exits 1. A direct dependency, or one through another gem in the host lockfile
(`thecore_example_overrides` → `thecore_ui_rails_admin`), is accepted; the host app is not checked.
Fixed in 3.21.0 (#40): before it, the action was written and the ATOM's next boot failed with
`undefined method 'assets' …` (then `uninitialized constant RailsAdmin::Config`).

**GEN-081 A generated action boots, and is shown only to who may run it.** Given the three actions
generated in a new app, one after the other, then the app and every `rails` command boot; an admin sees
their links (dashboard, a model's list, a record) and opens them; a user allowed the same pages but not
the actions sees no link, and opening one redirects. The action file sets no visibility, which leaves
RailsAdmin's default (`authorized?`); its commented example, uncommented, is a `visible do` block starting
with `authorized? &&`: rails_admin's `visible?` takes neither a value nor a block. Fixed in 3.24.0 (#57):
before it, the file had `visible? authorized?`, evaluated at boot with no request, and with rails_admin
3.3.2 the boot failed with `undefined method '[]' for nil` (existing files are not touched).

## ATOM generator

`thecore:atom NAME` (`Thecore::Generators::AtomGenerator`,
`lib/generators/thecore/atom/atom_generator.rb`, templates `abilities.rb.tt` and `seeds.rb.tt`,
ADR 0006 partially superseded by ADR 0012, ADR 0011/0013/0015), run through the gem's `thecore-atom`
executable (`exe/thecore-atom`) from the folder that will hold the ATOM, with `RepoFiles`
(`repo_files.rb`, `repo_files/`) for `CLAUDE.md`, the CI caller, the lint files, the coverage floor,
the ignore block and the Dummy app's `database.yml`. Content only since 3.24.0 (#57): no git
repository, no host Gemfile entry, nothing fetched. Task order: the guards (name, not inside an app,
existing `./<name>`, `--gem-host`, `--forge`, non-interactive fields), metadata and forge, `--with`
dependencies, `rails plugin new` (by absolute path, `--skip-bundle`), the Dummy app's database and
host pieces, scaffold directories and files, locales, removal of Rails' CI/style files, CI caller and
coverage floor, lint files, Behaviour inventory, JUnit report, Rakefile, Gemfile, gemspec, lint
preparation and autocorrect, `CLAUDE.md`, next steps. Shell-outs: `rails plugin new` (railties' own
executable with the running Ruby) and `rubocop -A`, with the name Shellwords-escaped. Callers:
`thecore-workspace add-atom --new` (thecore_devcontainer, in the Workspace's `atoms/`, always
`--non-interactive` with every field and `--forge`); the VS Code extension's `createATOM.js` until it
moves to the Workspace; developers.

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-036 | host contract | confirmed | `test/generators/thecore/exit_status_test.rb` |
| GEN-037 | other | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-038 | host contract | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-039 | host contract | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-040 | host contract | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-041 | host contract | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-042 | data integrity | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-043 | host contract | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-044 | other | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-045 | security | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-046 | security | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-047 | security | confirmed | `test/generators/thecore/atom_generator_test.rb`, `line_rubocop_test.rb` |
| GEN-048 | other | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-049 | other | confirmed | `test/generators/thecore/atom_generator_test.rb`, `line_rubocop_test.rb` |
| GEN-050 | external integrations | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-051 | security | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-052 | host contract | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-053 | other | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-075 | host contract | confirmed | `test/generators/thecore/atom_generator_test.rb` |
| GEN-076 | security | confirmed | `test/generators/thecore/atom_generator_test.rb`, `test/templates/app_template_test.rb` |
| GEN-086 | security | confirmed | `test/generators/thecore/trusted_publisher_test.rb`, `repo_files_test.rb`, `atom_generator_test.rb` |

**GEN-036 Guards run before anything is written.** Given a destination folder, then, in this order
and each writing nothing: a name not matching `/\A[a-z][a-z0-9_-]*\z/` (`'bad name'`) prints
`'bad name' is not a valid ATOM name - use lowercase letters, digits, underscores, or hyphens, starting with a letter (e.g. tcp_debugger).`;
a Rails app as destination is GEN-075; an existing `./<name>` prints `<name> already exists - choose a different name, …`;
`--gem-host=gems.example.com/path` prints `--gem-host=… is not a gem server host name - pass only the host …`;
`--forge=bitbucket` prints `--forge=bitbucket is not a forge - pass github or gitlab.`;
non-interactively, missing or invalid fields print
`Missing required flags for --non-interactive: --summary, --description, --author, --email, --url, --forge`
(only the failing ones; email must contain `@`, url must start with `http`). Every one exits 1.
Fixed in 3.21.0 (#32): before it, every guard exited 0. Since 3.24.0 (#57): `--forge`, `./<name>`
instead of `vendor/submodules/<name>`, no `vendor/submodules` guard.

**GEN-037 Names are underscored.** Given `thecore-atom my-atom`, then the ATOM is `./my_atom`, gem
`my_atom`; the generator's help says so ("NAME is underscored, as Rails does: my-atom becomes
./my_atom and the gem my_atom.").

**GEN-038 Non-interactive when told or when there is no TTY.** Given `--non-interactive`, or stdin
or stdout not a TTY, then no prompt is shown, the five fields come only from the options and the
dependencies only from `--with` (none when absent). Interactively each field is asked
(`Enter the summary of the ATOM, i.e. TCP Debugger:` …) until valid
(`The <field> is not valid. Please try again.`), then
`Which forge will host the ATOM (its CI is written for it)?` (`github`/`gitlab`) unless `--forge`
is given, and `Thecore ATOMs this ATOM depends on (comma separated, empty for none):` is asked until
every name resolves; `--with` given interactively skips that prompt.

**GEN-039 Dependencies come from a host app's lockfile.** Given a host `Gemfile.lock` resolving
thecore_backend_commons 3.16.x, named by `--lockfile` (relative to the current directory, default
`Gemfile.lock`; in a Workspace `../apps/<app>/Gemfile.lock`), when `--with=thecore_backend_commons`,
then the gemspec has `spec.add_dependency 'thecore_backend_commons', '~> 3.16'` after the Rails line
and `lib/<name>.rb` starts with `require 'thecore_backend_commons'`. A name the lockfile doesn't
resolve fails with `Not resolved by <lockfile>: <names>. Add each Thecore ATOM to the host app first (thecore ADR 0012), or check the name.`;
no lockfile with names given fails with `<lockfile> not found: --with needs a host app's resolved versions (--lockfile), run bundle install there first.`;
both before `rails plugin new`. Names are split on `,`, stripped, de-duplicated; empty means none.
A dependency the host resolves from a gem server other than rubygems.org adds
`source "<server>" do` / `  gem "<name>"` / `end` to the ATOM's Gemfile. A lock with PATH or GIT blocks
(gems used by path or from git) is read the same way: until 3.24.0 (#57) a PATH block stopped `thecore-atom`
with `Bundler::GemfileNotFound`.

**GEN-040 The engine is created with rails plugin new, by absolute path.** Given any destination,
then it runs, from it, `<ruby> <railties>/exe/rails plugin new <destination>/<name> -fG --skip-gemfile-entry --skip-hotwire --full --database=postgresql --skip-ci --skip-bundle`
(the railties and Ruby running the generator; abort on failure): the engine lands in `./<name>` with
its Dummy app also when a `bin/rails` above delegates, nothing is bundled while generating, and the
generator writes the gemspec's licence line and `MIT-LICENSE` that Rails leaves out inside an
application. Fixed in 3.21.0 (#41): before it, from a host with `bin/rails` the engine landed in the
wrong folder.

**GEN-041 The Dummy app's host pieces follow the dependencies.** Given no `--with`, then the Dummy
app gets only the Workspace's standard `database.yml` (GEN-042), no `abilities.rb` and no assets stub; its suite passes (`1 runs, 1 assertions, 0 failures`). Given
dependencies whose closure in the host lockfile brings `devise` or `cancancan`, it also gets
`test/dummy/app/models/ability.rb` (empty `Ability`), `test/dummy/config/initializers/devise.rb`,
`ApplicationCable::Connection`/`Channel` (kept if present) and
`config.assets = ActiveSupport::OrderedOptions.new.merge!(paths: [], precompile: [])` after
`config.load_defaults`; `config/initializers/abilities.rb` (`Abilities::<ClassName>`) only when the
closure brings `cancancan`.

**GEN-042 The Dummy app's databases are the ATOM's own.** Given a generated ATOM in `<ws>/atoms/<name>`
(or a git work tree named `<name>` in CI), then `test/dummy/config/database.yml` is the Workspace's
standard one (GEN-078) and its databases are `<name>_dev` and `<name>_test`, never the host's, on the
server of the `PG*` variables. Since 3.24.0 (#57): before it, `boot.rb` rewrote `DATABASE_URL`'s
database to `<name>_<RAILS_ENV>`; a Workspace sets no global `DATABASE_URL`.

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
escaped string literals, written as given (`--summary='Sum \0 with "q" #{x}'` and
`--author='A \1 "B"'` load back unchanged: no interpolation, no backreference),
`license = 'LicenseRef-Bancolini-Proprietary'`, `allowed_push_host = 'https://gems.example.com'`,
`source_code_uri = spec.homepage`, `changelog_uri` on `release/3`; `MIT-LICENSE` is deleted and
dropped from `spec.files`. With the default `rubygems.org` (or `RubyGems.org`): `license = 'MIT'`,
`allowed_push_host = 'https://rubygems.org'` and `MIT-LICENSE` is Rails' MIT text under
`Copyright <year> <author>`.

**GEN-046 The CI caller of the ATOM CI line, for the chosen forge.** Given `--forge=github`, then
only `.github/workflows/gempush.yml` (`name: ATOM CI`): it triggers on `push`, `pull_request` to
`release/3`, `schedule` `0 4 * * *` and `workflow_dispatch`, has `permissions: contents: write` and `id-token: write` (since 3.24.1, thecore_devcontainer#105) and one
job `uses: gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3` with
`publish-target: rubygems`, `licence-gate: blocking` and no `secrets:` (RubyGems trusted publishing, GEN-086),
or `publish-target: https://gems.example.com/` and `RUBYGEMS_AUTH_TOKEN: ${{ secrets.GEMS_REPO_CREDENTIALS }}`.
Given `--forge=gitlab`, then only `.gitlab-ci.yml`, including
`https://raw.githubusercontent.com/gabrieletassoni/thecore/atom-ci/v3/ci/versions.yml` and
`…/ci/gitlab/atom-ci.yml` with `ATOM_CI_PUBLISH_TARGET` `rubygems` or `https://gems.example.com/` and
`ATOM_CI_LICENCE_GATE: blocking`. Either way `.coverage-floor.yml` is `line: 71`, `branch: 100`: what a
fresh ATOM measures on the line (71.42% line, 100% branch), rounded down. Since 3.24.0 (#57): one forge, the
licence gate blocking, the coverage floor; before it both callers, the gate report-only.

**GEN-047 Lint and ignore files.** Given a successful run, then `.rubocop.yml` inherits
`https://raw.githubusercontent.com/gabrieletassoni/thecore/atom-ci/v3/ci/rubocop.yml` and disables
`Gemspec/RequireMFA`, `.rubocop` is `--ignore-parent-exclusion`, and `.gitignore` lists
`Gemfile.lock`, `/Gemfile.workspace`, `/Gemfile.workspace.lock` (since 3.24.0), `.rubocop-https*`,
`/.atom-ci/`, `Gemfile.atom-ci*`, `/sbom/`, `/licences/`, `/security-reports/`, `/coverage/`, `/.bundle/`, `/pkg/`, `*.gem`, `/tmp/`, `/log/*.log`, `/test/dummy/db/*.sqlite3`,
`/test/dummy/log/*.log`, `/test/dummy/storage/`, `/test/dummy/tmp/`, `/.env*` and
`/test/dummy/config/*.key`. The gem's copy of the line's base (`repo_files/line_rubocop.yml`, GEN-049)
has the same content as the line's. Fixed in 3.21.0 (#43): before it, no `.env*` or `*.key` entry.

**GEN-048 Free text in generated Ruby is written as given.** Given `--summary='Sum \0 with "q" #{x}'`,
then `lib/<name>.rb` gets the comment `# Sum \0 with "q" #{x}` above `module <ClassName>`
(whitespace runs collapsed to one space); the empty engine route block gets `# This ATOM's routes.`;
the `Engine` class gets a comment (GEN-084);
the author goes into `MIT-LICENSE` the same way. Fixed in 3.21.0 (#42): before it, the text was a
`gsub_file` replacement string, so `\0` became the matched `module <ClassName>`.

**GEN-049 Lint autocorrect with rubocop from the bundle or the installed gems.** Given `rubocop` and
`rubocop-rails` in the running bundle, then `BUNDLE_GEMFILE=<running Gemfile> bundle exec rubocop -A --format quiet --config <tmp>.yml`
runs in the ATOM; else, given both installed, `env -u BUNDLE_GEMFILE -u RUBYOPT <ruby> <rubocop 1.93.0, or the newest> -A --format quiet --config <tmp>.yml`.
That temporary config is the ATOM's `.rubocop.yml` with the line's base read from the gem's copy instead
of its URL (since 3.24.0): nothing is downloaded. When offences are left it prints the yellow `lint`
status `rubocop left offences in <name>: fix them before the first push (the ATOM CI line lints every push)`;
without them `rubocop and rubocop-rails are not installed: run \`rubocop -A\` in <name> before the first push (the ATOM CI line lints every push)`.

**GEN-050 CLAUDE.md from the gem.** Given a successful run, then `CLAUDE.md` is
`RepoFiles.atom_claude_md`: `# CLAUDE.md — <name>`, the summary, the release line `release/3`, the
pointer to the Workspace's working rules, the commands (`bundle install`, GEN-051's two test commands, `rubocop`, the installed one as in the
line's lint job, never `bundle exec rubocop`: the ATOM's own bundle doesn't have it), the CI caller and where the gem
publishes, and a `Peculiarities` placeholder. Nothing is fetched. Since 3.24.0 (#57): before it, it
was fetched from thecore's `samples/ATOM_CLAUDE.md`.

**GEN-051 Free text and next steps, no repository.** Given `--author='A \1 "B"' --email=a@b`, then
the author is written as given (GEN-045, GEN-048), no git repository is created and the yellow
`next_steps` status says `<name> is in <path>, content only: no git repository, no remote, no app uses it yet.`,
the test commands, the same as its CLAUDE.md's (`bundle install`,
`(cd test/dummy && env -u DATABASE_URL RAILS_ENV=test bin/rails db:create)`,
`env -u DATABASE_URL bundle exec rake test`: as the line's test job, they create and use `<name>_test` on
the `PG*` server also with a `DATABASE_URL` in the shell, #55) and `an app uses it as gem "<name>", "~> <major.minor>"` (inside the private
`source` block when `--gem-host` is set). Since 3.24.0 (#57): before it, `git init -b release/3` and
an initial commit by the author.

**GEN-052 No host Gemfile entry.** Given a successful run, then nothing outside `./<name>` is
written: the app that uses the ATOM pins it itself (`thecore-workspace link` tries it from the
Workspace's checkout until it is published). Since 3.24.0 (#57): before it, `gem "<name>", path:
"vendor/submodules/<name>"` was appended to the host Gemfile.

**GEN-053 Nothing fetched, so no fetch failure.** Given a run, then nothing is read from the network
before or during generation (GEN-076); a failure of `rails plugin new` itself, or later, leaves the
partial `./<name>`, which GEN-036's "already exists" guard refuses until it is removed by hand.
Since 3.24.0 (#57): before it, a `CLAUDE.md` fetch failure aborted before `rails plugin new`.

**GEN-075 thecore-atom, outside any app.** Given the gem installed, then its executable `thecore-atom`
(`exe/thecore-atom`, in the gemspec's `executables`) runs `thecore:atom` with the current directory as
destination root: `cd <ws>/atoms && thecore-atom my-atom …` writes `<ws>/atoms/my_atom` and nothing
else. Given a destination with `config/application.rb` (a Rails app, `bin/rails g thecore:atom`), then
it aborts, writing nothing, with `<root> is a Rails app: an ATOM is created outside any app, in the folder that will hold it (the Workspace's atoms/). Run \`thecore-atom <name> ...\` there, or \`thecore-workspace add-atom --new <name>\`.`
New in 3.24.0 (#57).

**GEN-076 Generating needs no network.** Given every TCP connection refused for the generating process
and every process it starts, when `thecore-atom` or `rails new --skip-bundle -m app_template.rb`
(installers declined) runs, then it succeeds and writes every file, with no connection even attempted: everything ships in the gem,
the line's rubocop base for the autocorrect included, so the repo is lint-clean offline too (an app's
autocorrect runs after its bundle, GEN-070). New in 3.24.0 (#57).

**GEN-086 A new RubyGems ATOM on GitHub needs no API key, and says what to register.** Given
`--forge=github` and the default `--gem-host`, then `.github/workflows/gempush.yml` passes no secret,
with a comment naming the registration, and the `next_steps` status ends with
`TrustedPublisher.pending`: register a GitHub Actions pending trusted publisher on
`https://rubygems.org/profile/oidc/pending_trusted_publishers` with gem name `<name>`, repository owner
and name from `--url` (`https://github.com/<owner>/<repo>`; any other URL: "the owner and name of the ATOM's
GitHub repository"), workflow repository `gabrieletassoni/thecore`, workflow file `atom-ci.yml`, no
environment, then put the account's ID as `rubygems-owner: "<ID>"` under `with:` (RubyGems creates a new
gem only for a named owner; the line's optional input). Given `--gem-host` or `--forge=gitlab`, no such
text. New in 3.25.0 (thecore_devcontainer#108): before it, the caller passed `RUBYGEMS_AUTH_TOKEN`.

## check_practices

`rails thecore:check_practices -- [--json] [--atom=NAME] [--fix]`
(`lib/tasks/thecore_generators_tasks.rake`, loaded by the Railtie's `rake_tasks`, task depends on
`:environment`) over `Thecore::CheckPractices` (`lib/thecore_generators/check_practices.rb`:
`run`, `Runner`, `Violation`, `Reporter`, `GenericFixTarget`; ADR 0001/0004). Four checks per
root (Scaffold Files, Models, Reloadable classes, Actions); `--fix` runs each fixable violation's lambda, which goes
through the action generators' own templates and `CompanionFiles` helpers, then re-scans. Callers:
the extension's `checkPractices.js` (`--json`, `--atom`, `--fix`, `execAllowNonZero`); no host
CI or rake task runs it. Probed in-process in a scratch app and read-only on eleven
host apps (`Thecore::CheckPractices.run(app_root:)`, no `--fix`).

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-054 | host contract | confirmed | `test/tasks/check_practices_task_test.rb` |
| GEN-055 | host contract | confirmed | `test/tasks/check_practices_task_test.rb`, `test/generators/thecore/host_bundle_test.rb` |
| GEN-056 | other | confirmed | `test/tasks/check_practices_checks_test.rb` |
| GEN-057 | other | confirmed | `test/tasks/check_practices_checks_test.rb` |
| GEN-058 | other | confirmed | `test/tasks/check_practices_actions_test.rb` |
| GEN-059 | data integrity | confirmed | `test/tasks/check_practices_actions_test.rb` |
| GEN-060 | other | confirmed | `test/tasks/check_practices_checks_test.rb` |
| GEN-061 | host contract | confirmed | `test/tasks/check_practices_checks_test.rb` |
| GEN-072 | host contract | confirmed | `test/tasks/check_practices_reloadable_test.rb` |
| GEN-073 | host contract | confirmed | `test/tasks/check_practices_reloadable_test.rb` |

**GEN-054 Task contract.** Given violations, when `rails thecore:check_practices`, then it prints
them grouped by file (`<file>:` then `  [ERROR] <message>` / `  [WARNING] <message>`, files sorted)
and exits 1 when at least one is an error, 0 when all are warnings; with none it prints
`✅ No violations found.` and exits 0. `-- --json` prints
`{"violations":[{"file":…,"line":0,"message":…,"severity":"error"|"warning","fixable":…,"code":…}]}`
(`line` is 0 except for GEN-072). Flags must follow `--`; an unknown flag raises `OptionParser::InvalidOption`
(read only). Fixed in 3.21.0 (#45): before it, warnings alone exited 1.

**GEN-055 Scope.** Given no `--atom`, then the host root and the ATOMs of its Thecore Workspace's
`atoms/` that the app's bundle uses, directly or through another gem, are scanned (alphabetically, none
outside a Workspace): the ones whose gem name is in `Gemfile.workspace.lock` while `thecore-workspace
link` has an ATOM linked, else in `Gemfile.lock` (without a lock, the host root alone). The Workspace's other
ATOMs are other apps'. `--atom=NAME` scans only that ATOM or ATOM worktree (GEN-079), bundled or not; an unknown name aborts with `No ATOM named 'nope' found at <ws>/atoms/nope (expected a nope.gemspec or nope.gemspec inside it).`,
exit 1. ATOMs bundled from a gem server are not scanned.

**GEN-056 Scaffold Files, only with actions.** Given a root with at least one action file, then a
missing `config/initializers/after_initialize.rb` or `assets.rb` is `Missing Scaffold File: after_initialize.rb`
(`missing_after_initialize`, `missing_assets`), and one without `Rails.application.configure do` /
`Rails.application.config.assets.precompile` (a commented line counts) is
`<file> is missing the \`<marker>\` marker` (`missing_<x>_marker`); all errors, never fixable. A root
without actions needs neither file. Fixed in 3.21.0 (#44): before it, every root needed both files.

**GEN-057 Models.** Given `app/models/foo.rb` with no concern include, then no model violation
(ADR 0001). Given `include Api::Foo` and `include RailsAdmin::Foo` with only
`app/models/concerns/api/foo.rb` = `module Api::Foo` / `end`, then three errors:
`Foo: api concern missing 'extend ActiveSupport::Concern' marker`,
`Foo: api concern missing 'cattr_accessor :json_attrs' marker` (`api_concern_missing_marker`) and
`Foo: includes RailsAdmin::Foo but its concern file is missing` (`orphan_rails_admin_include`);
`include Api::FooBar` does not count as `Api::Foo`. None is fixable. Models are checked in every
root, with or without actions.

**GEN-058 Actions.** Given action files in `config/<kind>s/` (host) or `lib/<kind>s/` (ATOM),
then: a file without `RailsAdmin::Config::Actions.add_action` or `http_methods` is
`action_file_missing_marker` (error, not fixable); a missing view/JS/SCSS companion is
`missing_companion_view|js|scss` (error, fixable: regenerated from that kind's own template); a
companion without its marker (`stylesheet_link_tag`/`javascript_include_tag`,
`document.addEventListener('turbo:load'`, `@keyframes sk-bounce`) is `companion_*_missing_marker`
(**warning**, not fixable); a missing require line in an existing `after_initialize.rb` is
`missing_action_require_line` (error, fixable); a locale file without
`<locale>.admin.actions.<name>` for one of its locales (looked up as GEN-029 writes it) is a
`warning` `missing_action_locale_entry` (fixable, written into every locale file). Probe: after
deleting `hello_world.js` and adding `fr.yml`, the scan reports `missing_companion_js` and two
`missing_action_locale_entry` for `fr.yml`; `--fix` recreates the JS and the entries and the re-scan
is `[]`. Fixed in 3.21.0 (#44): before it, a companion marker miss was an error.

**GEN-059 Fixes land in the root they were found in.** Given `--fix`, then each fix runs with
`destination_root` set to the violation's root (host or ATOM), even when the process's working
directory is inside another ATOM; a companion shared by two kinds with the same name is created
once, without a collision prompt; an existing file is never overwritten.

**GEN-060 Unloadable locale files are reported, not fatal.** Given a root with actions and a
`config/locales/*.yml` with `a: &x 1` / `b: *x` (or `d: 2026-01-01`), then the scan reports one
`unreadable_locale_file` warning per such file (`aliased.yml can't be read as plain YAML (Psych::AliasesNotEnabled): its action locale entries are not checked`,
`Psych::DisallowedClass` for the date), not fixable, and goes on with every other check. Fixed in
3.21.0 (#38): before it, `Thecore::CheckPractices.run` raised `Psych::AliasesNotEnabled` /
`Psych::DisallowedClass`.

**GEN-061 The audit flags real breakage.** Given an ATOM with models and no actions (no scaffold
files) and a host action whose companions were written by hand, then the scan reports no error for
them (exit 0). On the release/3 checkouts of eleven host apps of 2026-12-13 (read only) the remaining
errors are missing JS/SCSS companions (fixable), missing require lines and one missing `assets.rb` in a
root with actions; two hosts have none. Fixed in 3.21.0 (#44): before it, most violations came from
ATOMs without actions (model_driven_api in every host) and hand-written companions.

**GEN-072 Reloadable classes.** Given a Ruby file under a root's `app/`, `config/` or `lib/` (not a
generator's `templates/`) with a block passed to `config.after_initialize` or to
`on_load(:after_initialize)`, then each call in it that extends a class is a non-fixable error with its
line, `extension_in_after_initialize`: `User.include runs in after_initialize, once: the class loses it
at the first development code reload. Move it to to_prepare`. Such calls are `include`, `class_eval`,
`module_eval` and their `_exec` forms on anything; `prepend`, `extend`, `instance_eval`,
`define_method` and `define_singleton_method` when the receiver or an argument is a constant; the same
through `send`; and a reopened `class`. `ThecoreSettings::Setting`, never reloaded, is exempt with what
its own block does; `require` lines, other boot work and a model's own `after_initialize` callback are
not extensions. A file that can't be parsed is an `unreadable_ruby_file` error. An extension hidden in
a method the block calls, in a proc passed as `&block` or in a file it requires is not seen (thecore
ADR 0020, private ticket 7868).

**GEN-073 The reloadable check alone.** Given a repo that doesn't bundle this gem, when
`ruby lib/thecore_generators/reloadable_extensions.rb DIR`, with neither Rails nor a bundle, then it
prints `<file>:<line>: <message>` and exits 1, or `No class extended from after_initialize.` and 0; a
missing directory or a file that mentions `after_initialize` and can't be parsed exits 2. The ATOM CI
line runs it so.

## App template

`lib/templates/app_template.rb`, applied by `rails new … -m "$(dirname "$(gem which
thecore_generators)")/templates/app_template.rb"` (ADR 0005/0007, thecore_generators
#17/#23/#25/#27/#28/#29/#57), with `AppTemplateSettings` (`app_template_settings.rb`, its switches) and
`RepoFiles` (the files a new repo gets), both required by path from the installed gem. Content only
since 3.24.0 (#57): nothing fetched, no devcontainer, no `vendor/submodules`. Callers:
`thecore-workspace add-app --new` (thecore_devcontainer: non-interactive, installers on, the forge
and licence given, `--skip-git`, then its own repository, forge project and database); the VS Code
extension's `createApp.js` until it moves to the Workspace; developers. Probed with real generations,
installers on, against every job of the ATOM CI line's `feature/thecore-workspace-line` scripts
(pins, lint, practices, security and the host tests at the release moment, SBOM, licence gate).

| id | risk | status | test |
| --- | --- | --- | --- |
| GEN-062 | host contract | confirmed | `test/templates/app_template_test.rb` |
| GEN-063 | host contract | confirmed | `test/templates/app_template_test.rb` |
| GEN-064 | host contract | confirmed | `test/templates/app_template_test.rb` |
| GEN-065 | security | confirmed | `test/templates/app_template_test.rb` |
| GEN-066 | security | confirmed | `test/templates/app_template_test.rb` |
| GEN-067 | data integrity | confirmed | `test/templates/app_template_test.rb` |
| GEN-068 | host contract | confirmed | `test/templates/app_template_test.rb` |
| GEN-069 | other | confirmed | `test/templates/app_template_test.rb` |
| GEN-070 | host contract | confirmed | `test/templates/app_template_test.rb` |
| GEN-071 | host contract | confirmed | `test/templates/app_template_test.rb` |
| GEN-077 | host contract | confirmed | `test/templates/app_template_test.rb`, `test/generators/thecore/repo_files_test.rb` |
| GEN-078 | data integrity | confirmed | `test/generators/thecore/repo_files_test.rb` |
| GEN-080 | host contract | confirmed | `test/generators/thecore/repo_files_test.rb`, `atom_generator_test.rb`, `test/templates/app_template_test.rb` |

**GEN-062 Gemfile stack.** Given `rails new myapp … -m <template>`, then the Gemfile has
`gem "devise"`, `gem "cancancan"`, `gem "rails_admin"`, `gem "sassc-rails"`,
`gem "model_driven_api", "~> 3.14"`, `gem "thecore_ui_rails_admin", "~> 3.9"`,
`gem "thecore_backend_commons", "~> 3.16"`, `gem "thecore_background_jobs", "~> 3.3"`,
`gem "thecore_auth_commons", "~> 3.7"` (every ATOM `~> MAJOR.MINOR` from the Gemfile's source, the
line's pins job, thecore#54), `gem "rails-erd", group: :development`,
`gem "thecore_generators", "~> <this gem's major.minor>", group: :development`, `gem "rubocop", "1.93.0"`
and `gem "rubocop-rails", "2.38.0"` (`require: false`, development and test; no
`rubocop-rails-omakase`), `gem "image_processing", "~> 2.3"` and `gem "ruby-vips", require: false`,
then the commented optional ATOMs (`thecore_print_commons`, `thecore_tcp_debug`,
`thecore_download_documents`, `thecore_dataentry_commons`); Rails' lines become
`gem "rails", "~> 8.1.4", ">= 8.1.4.1"` and `gem "puma", ">= 7.2.1"`, and `propshaft` becomes
`gem "sprockets-rails"` (layout `stylesheet_link_tag "application"`, `app/assets/config/manifest.js`
written). No `solid_cache`, `solid_queue`, `solid_cable`, `kamal` or `thruster` line remains. Since
3.24.0 (#57): the pin form, rubocop, image_processing 2.

**GEN-063 Rails 8 defaults removed.** Given the same run, then there is no root `Dockerfile`,
`bin/docker-entrypoint`, `bin/thrust` or `config/deploy.yml`; the production section of
`database.yml` is the single database of `DATABASE_URL`; the Solid Queue puma plugin lines and
`.dockerignore`'s Kamal lines are removed. Since 3.24.0 (#57) no `vendor/submodules` or
`vendor/external`: ATOMs are the Workspace's.

**GEN-064 Boot pieces written before anything boots.** Given the same run, then it writes
`config/initializers/00_devise_orm.rb` (`require "devise/orm/active_record"`), the empty
`app/models/ability.rb` (`include CanCan::Ability`, `def initialize(user); end`),
`app/channels/application_cable/connection.rb` and `channel.rb` (kept if present) and
`config/cable.yml` with `development: adapter: async`, `test: adapter: test`,
`production: adapter: solid_cable, polling_interval: 0.1.seconds, message_retention: 1.day`
(byte-identical to thecore_backend_commons' installer template).

**GEN-065 The files of a new repo, from the gem.** Given the same run, then it writes, from
`RepoFiles` and never fetched: `CLAUDE.md` (`RepoFiles.app_claude_md`: what the app is, its commands,
its CI on the line, its licence, TODO placeholders; the working rules are the Workspace's),
`config/database.yml` (GEN-078), the CI of the forge (GEN-077), `.coverage-floor.yml` (`line: 100`,
`branch: 100`, what a new app measures in CI), `.rubocop.yml` (inherits the line's `ci/rubocop.yml`, Devise's initializer excluded
from `Layout/LineLength`), `.rubocop` (`--ignore-parent-exclusion`), `version` (`0.1.0`),
`test/integration/health_check_test.rb` (`get rails_health_check_path`, success) and, when the
licence is `MIT`, `MIT-LICENSE` (`Copyright <year> the <folder> authors`). It writes none of
`.devcontainer/`, `.thecore-template-version`, `vendor/submodules`, `vendor/external`, `AGENTS.md`,
`.github/workflows/security.yml`, and removes Rails' `.github/workflows/ci.yml`,
`.github/dependabot.yml` (and an emptied `.github/`), `bin/ci`, `config/ci.rb`. Since 3.24.0 (#57):
before it, `.devcontainer/`, CI, `CLAUDE.md` and agent docs were fetched from thecore's `samples/`.

**GEN-066 Ignore files.** Given the same run, with or without `--skip-git`, then `.gitignore` is
Rails' own (`/.env*`, `/log/*`, `/tmp/*`, `/storage/*`, …), `/config/master.key` (also with
`--skip-git`, where Rails adds none), then `/Gemfile.workspace`, `/Gemfile.workspace.lock` (the
alternative Gemfile pair of `thecore-workspace link`), `.rubocop-https*`, `/.atom-ci/`,
`Gemfile.atom-ci*`, `/coverage/`, `/sbom/`, `/licences/`, `/security-reports/`, then `/erd.*`: the diagram
rails-erd writes at every `db:migrate` in development. Since 3.24.0 (#57):
before it, no root `.gitignore` with `--skip-git`.

**GEN-067 Tests never touch development data.** Given the app's `config/database.yml` (GEN-078),
then its test database is `<base>_test` and its development one `<base>_dev`, never the same. Since
3.24.0 (#57): before it, `test/test_helper.rb` rewrote `DATABASE_URL`'s database.

**GEN-068 Asset pipeline warning.** Given a `rails new` whose Gemfile has no `propshaft` line and
`--asset-pipeline` other than `sprockets`, then a yellow warning says the template assumes
`--asset-pipeline=sprockets`.

**GEN-069 Switches, checked first.** Given `THECORE_APP_TEMPLATE_NON_INTERACTIVE=1` and no
`THECORE_APP_TEMPLATE_RUN_INSTALLERS`, then it aborts with
`THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_RUN_INSTALLERS is not -- set it to "true" or "false" …`;
with `RUN_INSTALLERS=please`, `THECORE_APP_TEMPLATE_RUN_INSTALLERS must be "true" or "false", got "please".`;
with no `THECORE_APP_TEMPLATE_FORGE`, `THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_FORGE is not -- set it to "github" or "gitlab" to say which forge's CI the app gets.`;
with `FORGE=bitbucket` (also interactively), `THECORE_APP_TEMPLATE_FORGE must be one of github, gitlab, got "bitbucket".`;
with no `THECORE_APP_TEMPLATE_LICENCE`, `THECORE_APP_TEMPLATE_NON_INTERACTIVE is set but THECORE_APP_TEMPLATE_LICENCE is not -- set it to the SPDX id of the app's licence (e.g. "MIT" for a public app) or to "proprietary".`
(never a silent MIT); with one that is not usable (also interactively),
`THECORE_APP_TEMPLATE_LICENCE must be an SPDX licence id or expression, or "proprietary", got "<value>".`;
each exits 1. `true`/`false` and `github`/`gitlab` (any case, stripped) decide without a prompt; a licence is an SPDX id or expression as written, `mit` (any
case) is `MIT` and `proprietary` (any case) is `LicenseRef-Bancolini-Proprietary`, the licence `thecore:atom`
gives an ATOM on a private gem server.
Interactively, an unset switch is asked: `Run \`bundle install\` and the standard installer generators (…) now? (y/n)`,
then `Which forge will host this app (its CI is written for it)? [github, gitlab]`, then `Which licence does this app have (an SPDX id such as MIT, or proprietary)?`
until the answer is usable. Every check and
question comes before any write: an abort leaves `rails new`'s skeleton as Rails wrote it (its
`propshaft` line and `Dockerfile`, no Thecore gem, no `CLAUDE.md`). Fixed in 3.21.0 (#47): before it,
the abort came after the Gemfile edits; forge and licence since 3.24.0 (#57).

**GEN-070 Installer chain.** Given installers on, then after the bundle it runs, aborting on the
first failure: `bundle install`, `devise:install --orm=active_record`, a commented
`# mount RailsAdmin::Engine -- already mounted by thecore_ui_rails_admin's own engine routes …` route
then `rails_admin:install app --asset=sprockets`, `active_storage:install`, `action_text:install`,
`bundle install`, `action_mailbox:install`, `erd:install`, `thecore_backend_commons:install`,
`thecore_background_jobs:install` (the opt-in S3 test, `THECORE_REAL_INSTALL=1`, runs it). After the
bundle (Rails' own or the chain's) it runs `bundle lock --add-checksums` (aborting on failure: the
line's SBOM reads the checksums) and `rubocop -A` on the gem's copy of the line's base (GEN-049), with a yellow `lint` status when
offences remain (since 3.24.0, #57).

**GEN-071 Workers from the environment.** Given a new app, then its `config/puma.rb` has no `workers`
line and its comment says that the backend's entrypoint sets `WEB_CONCURRENCY` from the container's
limits and Puma reads it by itself (thecore_devcontainer ADR 0011,
[#56](https://github.com/gabrieletassoni/thecore_generators/issues/56)). Existing host apps change
nothing.

**GEN-077 The CI of the chosen forge takes every job of the ATOM CI line.** Given
`THECORE_APP_TEMPLATE_FORGE=github`, then only `.github/workflows/ci.yml`: `push`, `pull_request` to
`release/3`, nightly `0 4 * * *`, `workflow_dispatch`, `contents: read`, env `ATOM_CI_LINE_REF:
atom-ci/v3`, `ATOM_CI_SBOM_APP_NAME: <folder>`, `ATOM_CI_SBOM_APP_LICENCE: <licence>`,
`ATOM_CI_SBOM_SUPPLIER: ${{ github.repository_owner }}`; jobs `test` (`uses:
gabrieletassoni/thecore/.github/workflows/host-test.yml@atom-ci/v3`), then `lint`, `security`,
`practices`, `pins`, `sbom`, `licences` (`ATOM_CI_LICENCE_GATE: blocking`), each checking out the
line at `ATOM_CI_LINE_REF` into `.atom-ci`, reading its `ci/versions.yml` and running
`.atom-ci/ci/bin/<job>`, none `continue-on-error`, and `nightly-security-reports`. Given `gitlab`, then
only `.gitlab-ci.yml`: includes of the line's `ci/versions.yml`, `ci/gitlab/host-test.yml` and
`ci/gitlab/host-security.yml` at `atom-ci/v3`, `image: $ATOM_CI_JOB_IMAGE`, no pipeline for tags, and
`lint`, `sbom`, `licences` (`ATOM_CI_LICENCE_GATE: blocking`) extending `.atom-ci-line`, which fetches
the line at the ref of the `ci/versions.yml` include and declares the SBOM's app name, licence and
supplier (`$CI_PROJECT_ROOT_NAMESPACE`). A forge other than these is an `ArgumentError` in
`RepoFiles`. New in 3.24.0 (#57).

**GEN-078 The standard database.yml.** Given `RepoFiles.database_yml` in a Rails root, then development
and test are `<base>_dev`/`<base>_test`, `<base>` being the folder directly under `apps/`, `atoms/` or
`worktrees/` holding the root (`<ws>/apps/my-app` → `my_app`, `<ws>/atoms/my_atom/test/dummy` →
`my_atom`, `<ws>/worktrees/my-app-42-fix` → `my_app_42_fix`), else the git work tree's root folder,
else the root's own folder, `-` turned into `_`; every environment is `adapter: postgresql` with no
host, port, user or password (libpq's `PG*` variables); production is `url: <DATABASE_URL>`. Shared by
host apps and ATOMs' Dummy apps; every file `RepoFiles` writes ships in the gem. New in 3.24.0 (#57).

**GEN-080 Every gem once.** Given a new app, with or without installers, then its Gemfile lists no gem
twice, so Bundler never warns `lists the gem ... more than once`: `rails_admin:install` appends
`sassc-rails` again, and the chain then drops every top-level `gem` line that repeats an earlier one,
whatever its quotes (`RepoFiles.without_repeated_gems`); a line with other options, in a group or
commented out stays. Given a new ATOM, then no gem is declared twice in its Gemfile and gemspec
together. Since 3.24.0 (#57): before it, an app with installers listed `sassc-rails` twice.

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
