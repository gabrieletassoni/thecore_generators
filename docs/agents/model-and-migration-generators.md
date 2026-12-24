# Model and migration generators

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (overview, why a generator hook, WorkspaceContext, AtomAware, ModelGenerator/MigrationGenerator, concern opt-in flags, AssociationWiring, key invariants). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## Background

Rails-native generators for Thecore 3 apps and ATOMs. This gem replaces scaffolding logic that
used to live only in the [Thecore VS Code extension](https://github.com/gabrieletassoni/thecore_code_extension)
(`addModel.js`/`addMigration.js`) by hooking Rails' own `rails generate model`/`rails generate
migration` commands directly, so the exact same Thecore conventions apply regardless of whether
a developer types the command in a terminal or triggers it from the extension. See
[ADR 0002](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0002-thecore-generators-gem-and-generator-hook-mechanism.md)
in the `thecore` repo for the full design rationale, and
[ADR 0001](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0001-application-record-defaults-over-generated-concerns.md)/
[ADR 0003](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0003-migration-driven-inverse-association-wiring.md)
for the two ADRs this gem's own feature set implements.

## Why a generator *hook*, not a new command

Rails already lets an ORM register itself as the target of `rails generate model`/`migration`
via `config.app_generators.orm :name, ...` — ActiveRecord does this for itself, and Mongoid does
the same for its own ORM. `ThecoreGenerators::Railtie` (`lib/thecore_generators/railtie.rb`)
does the identical thing:

```ruby
class Railtie < ::Rails::Railtie
  config.app_generators.orm :thecore, migration: true, timestamps: true
end
```

This is registered **at the class body level**, not inside an `initializer` block — deliberately
mirroring `active_record/railtie.rb`'s own placement. `config.app_generators` is a process-wide
singleton (`Rails::Railtie::Configuration#app_generators`) copied into `Rails::Generators.options`
early during boot; only running this at *require* time reliably wins by require order the same
way ActiveRecord's own registration does. Plain `rails generate model`/`rails generate migration`
therefore resolve to `Thecore::Generators::ModelGenerator`/`MigrationGenerator` (namespaces
`thecore:model`/`thecore:migration`, derived from module nesting the same way
`ActiveRecord::Generators::ModelGenerator` resolves to `active_record:model`) — **no new command
vocabulary** for developers to learn. `rails generate active_record:model`/`active_record:migration`
remain directly callable as an escape hatch; Rails only hides the overridden generator from
`--help`, it never blocks direct namespace invocation.

Both generator classes **wrap, not reimplement**, ActiveRecord's own: they inherit from
`ActiveRecord::Generators::ModelGenerator`/`MigrationGenerator`, so all attribute parsing,
migration-content templates, and model/module templates are inherited as-is. Everything below is
additive behavior layered with `super` calls, not a fork.


## `Thecore::Generators::WorkspaceContext` (`lib/generators/thecore/workspace_context.rb`)

A Ruby port of `thecore_code_extension`'s `libs/workspaceContext.js` gemspec-presence detection
(`atomRootOf`/`hasGemspec`), in the Thecore Workspace layout since 3.24.0 (#57, thecore_devcontainer
spec 2): host apps under `<workspace>/apps/` (ticket worktrees under `<workspace>/worktrees/`), ATOMs
under `<workspace>/atoms/`, one checkout each, shared by every app; nothing here knows
`vendor/submodules` any more. The extension resolved workspace context from a right-clicked VS Code
folder; a terminal invocation has no such folder, so this module resolves it from the invoking
process's `Dir.pwd` instead.

- **`atoms_dir(app_root)`** — `<workspace>/atoms` when `app_root`'s parent folder is `apps` or
  `worktrees`, else `nil` (an app outside a Workspace has no ATOMs to target).
- **`atom_root_of(dir)`** — walks up from `dir` until the immediate parent directory is named
  `atoms`; that child is the ATOM root. Returns `nil` if `dir` isn't inside an `atoms/<atom>/`
  tree at all.
- **`gemspec_path_for(atom_dir)`/`valid_atom_dir?`** — an ATOM directory is valid only if it
  contains `<dirname>.gemspec` or the dash-to-underscore variant (gem names can't contain
  dashes) — ported from `hasGemspec`.
- **`atom_dir_for(cwd:, app_root:, atom_name: nil)`** — the single entry point generators call.
  When `atom_name` (a `--atom=NAME` option) is present, it resolves
  `<workspace>/atoms/<atom_name>` directly (outside a Workspace it raises, naming the layout) (only a plain name matching
  `PLAIN_ATOM_NAME`, `/\A[a-zA-Z0-9][\w.-]*\z/`: never a path, thecore_generators#34), **skipping `cwd`-based detection
  entirely** — this is what lets `--atom=NAME` work "from anywhere", independent of `cwd`.
  Otherwise it falls back to `cwd`-based `atom_root_of` detection. Raises `Thor::Error` (not a
  silent nil) when an explicit `--atom=NAME` doesn't resolve to a valid ATOM, or when `cwd`
  lands inside an ATOM of the app's Workspace that has no gemspec.
  A cwd-detected ATOM is only honored when it is `app_root` itself or an ATOM of the app's own
  Workspace (`atoms_dir(app_root)`) — any other `atoms/<x>` above cwd (an ATOM's own `test/dummy`,
  or this gem's own test suite run from a checkout at `<workspace>/atoms/thecore_generators` with a
  tmp `destination_root` nested inside it) is ignored, otherwise every generated file would be
  redirected out of `destination_root` into that enclosing directory. For a real `rails
  generate` the app root is always an ancestor of cwd, so the normal outcome is unchanged.
- **ATOM worktrees** (GEN-079) — `<workspace>/worktrees/<atom>-<ticket>/`, a checkout with exactly one
  `*.gemspec` and no `config/application.rb` (`atom_worktree?`), is a target by `--atom=<folder>` (after
  `atoms/<folder>`) and by cwd, never listed by `all_atom_dirs`. `gem_name_of(atom_dir)` gives the gem's
  name from the gemspec: a worktree's folder is not named after it.
- **`HostBundle`** (`host_bundle.rb`) — the gems an app's bundle resolves, read from its lock
  (`Gemfile.workspace.lock` while an ATOM is linked, else `Gemfile.lock`): the action generators'
  `thecore_ui_rails_admin` check and check_practices' scope.
- **`model_root_for(class_name:, app_root:, atom_dir: nil)`** — a different lookup, used only by
  `AssociationWiring` (below): given a model's class name, finds which app/ATOM its
  `app/models/<name>.rb` file actually lives under (host app's own `app/models` first, then the ATOM being generated into, then each
  valid ATOM of the app's Workspace `atoms/`, alphabetically). Returns the absolute app/ATOM root, or
  `nil` if the model doesn't exist anywhere yet — `AssociationWiring` then wires nothing
  (thecore_generators#35).

**The `Dir.pwd`-reset gotcha** (why `--atom=NAME` exists at all, not just cwd-detection): a
generator process's own `Dir.pwd` is **not** reliable to lean on when the invoker is anything
other than a real interactive terminal already `cd`'d into the right place. Plain `rails` (as
opposed to a host app's `bin/rails` invoked by an explicit path) is `railties`' `exe/rails`,
which — via `Rails::AppLoader.exec_app` — walks *up* the directory tree from `Dir.pwd` looking
for `bin/rails`, `Dir.chdir("..")`-ing at every step, and only then `exec`s it. By the time the
actual generator code runs, `Dir.pwd` has already been reset to the host app root, not wherever
the calling process (e.g. a VS Code extension spawning a child process with an explicit `cwd`)
originally set it. `--atom=NAME` exists precisely so a caller that already knows which ATOM it
means (the VS Code extension always does — it resolved the target folder itself) can bypass
`Dir.pwd`-based detection entirely rather than fighting this reset. See
`thecore_code_extension`'s own `CLAUDE.md` (`addModel`/`addMigration` section) for the concrete
consumer-side walkthrough of this exact failure mode.

## `Thecore::Generators::AtomAware` (`lib/generators/thecore/atom_aware.rb`)

Shared by both `ModelGenerator` and `MigrationGenerator` (`include`d into each). Adds the
`--atom=NAME` class option and redirects file placement into the detected/named ATOM, or leaves
Rails' own default placement (relative to `destination_root`, already the host app root for a
real `rails generate` invocation) untouched when no ATOM applies.

Two distinct placement mechanisms need separate handling, since ActiveRecord's own generators
don't derive both from `destination_root`:

- **Model/module/test files** are `template`d at paths relative to `destination_root` —
  overriding `destination_root` itself, in `initialize`, redirects all of these (including the
  file `hook_for :test_framework` generates, since Thor's `_shared_configuration` passes the
  already-overridden `destination_root` on to hooked generators automatically).
- **The migration file's directory** instead comes from
  `ActiveRecord::Generators::Migration#db_migrate_path`, computed from
  `Rails.application.config.paths["db/migrate"]` — always the real app root, regardless of
  `destination_root`. `AtomAware` overrides `db_migrate_path` separately to redirect it too.

`host_app_root` is captured *before* `destination_root` is (possibly) overridden — it's the
stable anchor `WorkspaceContext.model_root_for` searches from, and the correct app-root anchor
for resolving an explicit `--atom=NAME` in the first place (which must be resolved against the
*pre-override* root, not the ATOM dir currently being computed).

## `Thecore::Generators::ModelGenerator`/`MigrationGenerator`

Resolved automatically once the Railtie registers the `:thecore` ORM (see above). Both:

- `include Thecore::Generators::AtomAware` and `Thecore::Generators::AssociationWiring`.
- Override `create_model_file`/`create_migration_file` respectively, always calling `super`
  first, then their own additive behavior — the same "wrap, don't reimplement" contract as
  the rest of the gem.
- Set `source_root`/`source_paths` explicitly to `ActiveRecord::Generators::ModelGenerator`'s/
  `MigrationGenerator`'s own template directory: `Rails::Generators::Base`'s auto-computed
  `default_source_root` derives its path from *this* class's own `base_name`/`generator_name`
  (`"thecore"`/`"model"` or `"migration"`), which doesn't exist on disk, so it would silently
  resolve to `nil` without this override. `ModelGenerator` additionally unshifts its own
  `templates/` directory (holding `api_concern.rb.tt`/`rails_admin_concern.rb.tt`) onto
  `source_paths` (plural — `source_root` only holds one path).
- `MigrationGenerator` needs `AssociationWiring` too, not just `ModelGenerator` — because
  `rails generate model Foo x:references` creates its migration via
  `ActiveRecord::Generators::ModelGenerator#create_migration_file`, a *different* method than
  `MigrationGenerator`'s own `create_migration_file`, so both host classes need their own hook
  into it (both wire it the same override-then-super-then-call pattern).

## Concern elimination + opt-in flags (ADR 0001)

Per [ADR 0001](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0001-application-record-defaults-over-generated-concerns.md),
`Api::ModelName`/`RailsAdmin::ModelName` concern files are **no longer generated by default** —
the no-customization case now relies entirely on the default `json_attrs`/`navigation_label`/
`navigation_icon` behavior that `model_driven_api` and `thecore_ui_rails_admin` `include` into
every `ApplicationRecord` subclass automatically via
`ThecoreBackendCommons::DefaultModuleRegistry` (see those gems' own `CLAUDE.md`s). `Endpoints::ModelName`
was never generated by default in the first place and stays that way — add one by hand, following
the `to_prepare` + `class_eval` pattern, only when a real custom action is needed.

`ModelGenerator` adds two `class_option`s, both `false` by default:

```bash
rails generate model Foo name:string --with-api-concern --with-admin-concern
```

- `--with-api-concern` — scaffolds `app/models/concerns/api/foo.rb` (from
  `templates/api_concern.rb.tt`) and inserts `include Api::Foo` into the model's class body via
  `insert_into_file` (matched against the full class name, `after: /^class Admin::Foo < .*\n/` for a
  namespaced model, thecore_generators#33).
- `--with-admin-concern` — same for `app/models/concerns/rails_admin/foo.rb`/`RailsAdmin::Foo`.

These templates are a port of `addModel.js`'s previous `api_concern.rb`/`rails_admin_concern.rb`
templates and model-file-rewrite behavior, passed through `LintReady` (below), kept available for the case where customization is already known to be needed *at
generation time*. The more common case — realizing customization is needed *after* the model
already exists — is to add the concern file by hand directly; see the README's "Adding a concern
by hand" section for the exact snippet (it composes correctly with the default module via
`ModelDrivenApi.smart_merge`/RailsAdmin's last-write-wins setters, since the default always
applies first via `ApplicationRecord.inherited` and the class body's own `include` always runs
after).

Test file generation is **never suppressed** — no `--skip-test-framework` equivalent exists;
`hook_for :test_framework` runs exactly as it does for `active_record:model`; the task after it,
`adapt_test_files`, adapts what it wrote (Thor runs a class's new public methods after the inherited ones).

## What changes in the files Rails writes (GEN-084, GEN-085)

- **`Thecore::Generators::LintReady`** (`lint_ready.rb`) rewrites the model, namespace, concern and model
  test files, once written by `super`, in the form the line's cops want and `rubocop -A` can't give: frozen
  string literal, single quotes, a documentation comment, `module Admin` around `class Widget`. The compact
  `class Admin::Widget` stays when an existing parent is a class (`namespace_class?`). A file that starts with
  the frozen-literal comment is left alone. A model's comment is "The Stop model (TODO: …)", not a bare
  `TODO:`, which `Style/Documentation` doesn't count. `ModelConcernsInitializer` does the same for the
  `Engine` or `Application` class it edits: a comment when there is none (`COMMENTS`).
- **`Thecore::Generators::UnresolvedFixture`** (`unresolved_fixture.rb`) comments out the records of the new
  fixture when a referenced model has no `test/fixtures/<models>.yml` with `one` and `two` in the same app or
  ATOM. No record of the other model is made up: its required columns aren't known here. A polymorphic
  reference and one to the model itself are left to Rails.

## `Thecore::Generators::AssociationWiring` (`lib/generators/thecore/association_wiring.rb`, ADR 0003)

Rails' own migration generator only ever wires the *owning* (`belongs_to`) side of a
`references`/`add_reference` column — the inverse `has_many`/`has_one` side has always been
manual. This module detects `references` attributes on the migration being generated and writes
the missing inverse side into the *target* model's canonical per-model concern, following the
cross-ATOM extension pattern GUIDE.md §4.5 already documents
(`config/initializers/concern_<model>.rb` + a `TargetModel.include ...` line in the
`model_concerns` initializer of the app's class or the ATOM's engine, thecore ADR 0020).

`include`d by both `MigrationGenerator` (standalone `rails generate migration ... x:references`)
and `ModelGenerator` (`rails generate model Foo x:references`) — see above for why both need
their own hook into it. Entry point: `wire_inverse_associations_from_references`, called after
`super` from each host's `create_migration_file` override. No-ops early when `--no-migration` was
passed (`ModelGenerator`'s own option), when there are no `attributes` at all, when `table_name`
is blank, or when none of the attributes are `reference?`.

For each `references` attribute found:

0. **Skips** (thecore_generators#35): a polymorphic reference (`commentable:references{polymorphic}`)
   has no single target model, so nothing is written and a `skip` status says to write the inverse
   by hand on each owner (`has_many :comments, as: :commentable`). A target model that
   `WorkspaceContext.model_root_for` finds nowhere (not yet generated) is skipped too, with a
   yellow status naming the association to add once it exists: a registration of a missing
   constant would make every later boot raise `NameError`.
1. **Cardinality prompt** (`prompt_cardinality_for`) — with a real TTY (both `$stdin.tty?` and
   `$stdout.tty?`) and no `--non-interactive` flag, asks via Thor's own `ask`/`limited_to:`:
   `"Inverse association on <TargetModel> for this reference (has_many/has_one/skip)?"`,
   defaulting to `has_many`. **Non-interactively** — no real TTY (CI, the VS Code extension's
   shelled-out invocation, any scripted call) or `--non-interactive` explicitly passed —
   defaults straight to `has_many` with no prompt at all; a `skip` answer (interactive only)
   writes nothing.
2. **Association line** — `has_many :<owning_table_name>` or
   `has_one :<owning_table_name.singularize>`.
3. **Write the target concern** (`write_target_concern`) — `config/initializers/concern_<target_model>.rb`,
   module `<Owner>Concern<TargetModel>` (`ConcernModule.name_for`, GEN-082): `MainApp` for a host app, the
   camelized gem name for an ATOM, the target without `::` (`VehicleRegistryConcernVehicle`). With one name for every
   owner, an app and an ATOM extending the same model reopened the same module, and the boot stopped with
   `MultipleIncludedBlocks`. If the file doesn't exist yet, it's created with a
   **generator-maintained header comment** (`HEADER_COMMENT`) explicitly warning "Do not
   hand-edit the generated section: a future generator run may append to it again, and hand
   edits are not accounted for" — plus an `extend ActiveSupport::Concern` / `included do ... end`
   skeleton. If it already exists, the association line is inserted right after
   `included do\n` via regex match, **idempotently**: `insert_association_into_existing_concern`
   first checks whether that exact line (anchored, whitespace-tolerant) is already present and
   `say_status :skip` instead of duplicating it. A second, later migration adding a *different*
   reference to the *same* target model appends into the same existing concern file rather than
   creating a second one. An existing file keeps the module it defines, `Concern<TargetModel>` before
   3.24.0 (`ConcernModule.defined_in`, GEN-083), and that name is the one registered; with no
   `included do` block in it, nothing is written nor registered.
4. **Register the concern** (`register_concern`, thecore ADR 0020) — `TargetModel.include
   <the concern>` goes at the top of the `to_prepare` block of the `<name>.model_concerns`
   initializer, in the `Rails::Application` class of `config/application.rb` or the `Rails::Engine`
   class of `lib/**/engine.rb` (`ModelConcernsInitializer`, source text in and out, read with Prism). Missing, the initializer is added at the end of the
   class, `after: "thecore_backend_commons.default_modules"`. The block runs at boot and after every
   development code reload; from a `config/initializers` file it would load the target before every
   gem's default modules are registered, and change its `json_attrs`. A registration already in that
   class or in `after_initialize.rb` is not repeated; with no class to register in, the line to add by
   hand is printed.
5. **Cross-boundary logging** (`log_cross_boundary_dependency`) — per ADR 0003, the generated
   concern **always** lives in the *invoking* app/ATOM (`destination_root`), never the target
   model's own, even when the target model actually lives elsewhere. This matters because the
   generated `TargetModel.include ...` line then depends on that model's constant being
   loaded, which requires a real gem/path dependency a human has to add — this module never
   edits a gemspec/Gemfile itself, it only **logs** (`say_status :dependency`, yellow) a concrete
   hint: `spec.add_dependency "<gem>"` when both sides are ATOMs, a `path:` Gemfile line when the
   invoking side is the host app and the target is an ATOM, or a "confirm this is intentional"
   note when the target lives in the host app but the invoker is an ATOM (no manifest line
   applies there). Resolved via `WorkspaceContext.model_root_for` — compared against
   `destination_root`/`host_app_root` to decide which of the two "sides" is host-app vs. ATOM.

`--non-interactive` (`class_option`, default `false`) is declared once, in `AssociationWiring.included`,
so it's available on both host generator classes automatically.


## Key invariants and gotchas

- **Guard errors exit 1.** Every generator class `extend`s `Thecore::Generators::ExitOnFailure`
  (`lib/generators/thecore/exit_on_failure.rb`, thecore_generators#32): Thor prints the
  `Thor::Error` message and exits 1, where Rails' generators default to exit 0.

- **Never reimplement ActiveRecord's own generator logic.** Every override in this gem calls
  `super` first (or last, for placement-only overrides like `db_migrate_path`) and adds behavior
  on top — attribute parsing, template rendering, and migration-content generation are 100%
  inherited. If a change here requires touching attribute-parsing logic, that's a signal the
  design has drifted from the "hook, don't fork" principle in ADR 0002.
- **`Dir.pwd` cannot be trusted for ATOM detection from a spawned child process** — see
  `WorkspaceContext`'s section above. Any new caller that shells out to `rails generate` from
  another process (CI, an editor extension, a rake task) must pass `--atom=NAME` explicitly
  rather than relying on cwd-based detection.
- **`AssociationWiring`'s prompt must never run without a real TTY behind it** — a caller with
  no TTY (CI, a shelled-out extension command) that forgets `--non-interactive` doesn't hang
  forever thanks to the `$stdin.tty? && $stdout.tty?` guard in `interactive_association_prompt?`,
  but relying on that guard instead of passing `--non-interactive` explicitly is fragile; always
  pass it from a non-interactive caller.
- **The generated per-model concern files are marked generator-maintained** (`HEADER_COMMENT`) —
  never hand-edit the section below that comment; a future generator run may append into it
  again and won't account for manual edits.
- **`--with-api-concern`/`--with-admin-concern`**: to change the shape of a freshly-generated concern,
  update `lib/generators/thecore/model/templates/*.tt` here (the single source of truth;
  `thecore_code_extension` no longer renders its own), and keep it clean for the line's cops (GEN-084).
- **The Gemfile holds only `gemspec` and dev/test gems** (thecore ADR 0012/0014): the Dummy app
  bundles no other ATOM, so the runtime default modules of `model_driven_api` and
  `thecore_ui_rails_admin` are tested in those gems, not here.
