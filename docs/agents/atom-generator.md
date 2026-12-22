# ATOM generator

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (`Thecore::Generators::AtomGenerator`, `rails generate thecore:atom`). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## `Thecore::Generators::AtomGenerator` (`lib/generators/thecore/atom/atom_generator.rb`, thecore_generators#20, ADR 0006)

`rails generate thecore:atom NAME` — a Ruby port of `thecore_code_extension`'s `createATOM.js`.
Structurally unlike every other generator in this gem: it does **not** `include
Thecore::Generators::AtomAware` and declares no `--atom=NAME` option, since creating a *new* ATOM
only ever makes sense from a host app's own root — `destination_root` stays fixed at that root
for the entire generator run, and every path this class writes is expressed relative to it via
the private `atom_root` method (`"vendor/submodules/#{file_name}"`), rather than via
`AtomAware`'s `destination_root=` redirection trick.

**Two Gemfiles, one `#gem` action** — the host app's own (`destination_root/Gemfile`) and the
freshly-scaffolded ATOM's own (`vendor/submodules/<name>/Gemfile`) are both mutated, but only
the first can go through `Rails::Generators::Actions#gem` (used once, in
`add_gem_to_host_gemfile`): that method's own implementation always writes via `in_root { ... }`,
and `Thor::Actions#in_root` is hardcoded to `inside(@destination_stack.first) { yield }` — the
*original* destination_root, not whatever `inside` might currently have pushed onto the stack.
So `#gem` can never be redirected into a nested path no matter how it's wrapped. The ATOM's own
Gemfile is instead mutated via plain `append_to_file` calls against an explicit relative path
(`File.join(atom_root, "Gemfile")`) — no `inside` needed there at all, since `create_file`/
`template`/`append_to_file`/`gsub_file`/`empty_directory` all resolve their given path against
the *current* `destination_root` (`@destination_stack.last`, via the public `destination_root`
reader), which never moves in this generator.

**`inside("vendor/submodules") { run(...) }` is reserved for the two places that need a real,
OS-level `Dir.chdir`** — `create_rails_engine`'s `bundle exec rails plugin new` shell-out, and
`git_init_and_commit`'s `git init`/`git add`/`git commit` — since `Thor::Actions#run` shells out
via bare `system`/`Open3`, which only respects the process's actual cwd, not Thor's own
path-prefixing logic. `inside` does both: it pushes onto `@destination_stack` (redirecting
`destination_root` for the duration, irrelevant here since these blocks don't create files
directly) **and** does a real `FileUtils.cd`, which is the part that matters for `run`.

**Why `bundle exec rails plugin new`, not `createATOM.js`'s bare `rails plugin new`**: a
deliberate addition over the JS original, which shells a bare `rails` relying entirely on
whatever's globally on `PATH`. In the real host-app case this costs nothing — cwd already sits
under that app's own Gemfile either way (`vendor/submodules` is a subdirectory of the app;
`bundle exec`'s own upward Gemfile search, or the plain `rails` walk-up to `bin/rails`, both
land on the same place) — but it makes gem resolution explicit rather than incidental, and it's
what makes the generator's own test suite tractable at all (see below).

**The engine path is absolute** (thecore_generators#41): in a host with a standard `bin/rails`
(every real host, and the VS Code extension's Create ATOM runs exactly there), railties'
`exe/rails` delegates `rails plugin new` to that `bin/rails`, which runs from the host root, so a
bare `<name>` created the engine at `<host>/<name>`. `create_rails_engine` passes
`File.join(destination_root, "vendor/submodules/<name>")`, computed before `inside` moves
`destination_root`. Inside an application Rails also leaves out `MIT-LICENSE` and the gemspec's
`spec.license` line: `setup_gemspec` writes the licence line (after the description) and
`write_licence_file` writes the whole `MIT-LICENSE` (`MIT_LICENCE_BODY`, Rails' own text) itself.
Every substitution of free text (author, summary, description, URL) uses the block form of
`sub`/`gsub_file`, so `\0`/`\1` in the text are written as given (thecore_generators#42).

**A minimal ATOM on the ATOM test standard** (thecore_generators#30, ADR 0012 in `thecore`, which
partially supersedes ADR 0006). The generated ATOM depends only on what its author asks for, and
its CI is the shared ATOM CI line `atom-ci/v3` (ADR 0011) from the first commit.

- **Dependencies** (`collect_dependencies`, a task method that runs before `rails plugin new`, so a
  wrong name creates nothing): `--with=<atom,...>` (always used when given, even interactively), or
  the prompt `DEPENDENCIES_PROMPT` ("Thecore ATOMs this ATOM depends on (comma separated, empty for
  none):"), asked again after an error until every name resolves. `resolve_dependencies` reads the
  host app's `Gemfile.lock` (`destination_root/Gemfile.lock`, `Bundler::LockfileParser`): a name it
  doesn't resolve, or a missing lockfile when names were given, is a `Thor::Error`
  non-interactively and a red `say_status` interactively. Each name becomes `~> X.Y` of the
  resolved version. It returns `{ name => requirement }` (also kept in `@dependencies`). Any
  resolved gem is accepted, not only `thecore_*`: the VS Code extension's multi-select offers the
  ATOMs. `--skip-api-admin-deps` and the old `MODEL_DRIVEN_API_REQUIREMENTS` /
  `THECORE_UI_RAILS_ADMIN_VERSION` constants are gone.
- **Gemspec** (`setup_gemspec`): Rails' `spec.add_dependency "rails"` line becomes
  `RAILS_REQUIREMENTS` (`>= 8.1, < 8.2`, the line's Rails line; the upper bound because ATOMs
  commit no lockfile) followed by one `spec.add_dependency` per chosen ATOM;
  `required_ruby_version >= 3.3`. Licence (ADR 0015): `MIT` on RubyGems, with `MIT-LICENSE`'s
  copyright line naming `--author` (Rails writes the git user); with a private `--gem-host`
  `LicenseRef-Bancolini-Proprietary`, `MIT-LICENSE` deleted and dropped from `spec.files`.
  `lib/<name>.rb` gets a `require` per chosen ATOM (`setup_gemfile`).
- **Gemfile** (`setup_gemfile`, rewritten whole): `source "https://rubygems.org"`, `gemspec`, then
  `DEV_TEST_GEMS` (`pg`, `minitest ~> 5.25` because Rails' runner breaks on Minitest 6,
  `minitest-reporters ~> 1.8` for the JUnit report). The one addition is `private_sources`: a
  chosen ATOM the host resolves from a gem server other than RubyGems gets a `source "<server>" do
  gem "<name>" end` block, since the ATOM's own bundle has no other source for it.
- **Dummy app host pieces** (`configure_dummy_host_app`), only when `needs_dummy_host_pieces?`:
  the chosen ATOMs' closure in the host's resolution (`dependency_closure`, their dependencies
  followed through the lockfile) includes `devise` or `cancancan`. Then the dummy gets the
  pilot's empty `Ability`, Devise's ORM hook initializer, `ApplicationCable::Connection`/`Channel`
  (Rails 8 no longer writes them; thecore_backend_commons includes its cable authentication into
  them at boot) and, in `test/dummy/config/application.rb`, `DUMMY_ASSETS_CONTENT`:
  `config.assets = ActiveSupport::OrderedOptions.new.merge!(paths: [], precompile: [])`. That is a
  host-contract stub (ADR 0014 kind C): thecore_backend_commons (`config.assets.prefix`) and
  mission_control-jobs through thecore_background_jobs (`.paths`, `.precompile`) configure the
  host's asset pipeline at boot, a host app has Propshaft, the Dummy app has no asset gem (the
  Gemfile rule above); without it boot fails with `undefined method assets`. The ATOM's own
  `config/initializers/abilities.rb` (`include CanCan::Ability`) is written only when the closure
  brings `cancancan` (`brings?`).
- **What Rails adds and the line replaces** (`remove_rails_ci_and_style`): `.rubocop.yml`
  (omakase) and `bin/rubocop`, the dummy's `bin/ci` and `config/ci.rb`, its Propshaft initializer
  and the `config.assets.quiet` line of its `development.rb` (Propshaft left the Gemfile).
- **CI** (`create_ci_files`): only the thin callers of the line's README. `gempush.yml` ("ATOM
  CI"): `push`, `pull_request` to `release/3`, `schedule` `0 4 * * *` (the nightly, 05:00
  Europe/Rome in winter) and `workflow_dispatch`, `contents: write`, one job `uses:
  gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3` with `publish-target:
  rubygems` and `RUBYGEMS_AUTH_TOKEN`, or with a `--gem-host` `publish-target: https://HOST/` and
  `RUBYGEMS_AUTH_TOKEN: ${{ secrets.GEMS_REPO_CREDENTIALS }}` (the workflow's secret is the
  publish target's key, whatever its name). `.gitlab-ci.yml`: `include: remote:` of the line's
  `ci/versions.yml` and `ci/gitlab/atom-ci.yml`, `ATOM_CI_PUBLISH_TARGET` `rubygems` or
  `https://HOST/`. The GitLab nightly is a pipeline schedule the Nightly watcher creates (ADR
  0018). The licence gate stays report-only (the line's default) until the ATOM's licence issues
  are closed; the callers' comments say how to switch it. `script/security_summary.rb` is no
  longer fetched: the line provides it.
- **Lint files** (`create_lint_files`): `.rubocop.yml` inheriting
  `https://raw.githubusercontent.com/gabrieletassoni/thecore/atom-ci/v3/ci/rubocop.yml` (no
  `.rubocop_todo.yml`: a new ATOM has no offences to freeze) with `Gemspec/RequireMFA` off (the
  line publishes with an API key, which an MFA-required gem refuses without a one-time password),
  `.rubocop` with `--ignore-parent-exclusion`, and `.gitignore` (`GITIGNORE_CONTENT`:
  `Gemfile.lock`, `.rubocop-https*`, the files the line's scripts write locally, build and dummy
  runtime files, `/.env*` and `/test/dummy/config/*.key` (thecore_generators#43); `rails plugin
  new -G` writes none). No `config/brakeman.ignore` or
  `.bundler-audit.yml`: they are added only when a finding is accepted.
- **Lint-clean output**: Rails' templates follow its omakase style (double quotes, spaces inside
  array brackets, no frozen-string comment), about 140 offences against the line's base.
  `prepare_sources_for_lint` fixes what rubocop can't autocorrect (a doc comment from `--summary`
  on the top-level module, a comment in the empty engine route block); `autocorrect_lint` then
  runs `bundle exec rubocop -A --format quiet` in the ATOM with `BUNDLE_GEMFILE` set to the running
  bundle (`Bundler.default_gemfile`: the host app's, or this gem's in its tests) when that bundle
  has `rubocop` and `rubocop-rails` (`Gem.loaded_specs`; MyTask has both). Without them, or when
  offences remain, it logs a yellow `lint` status saying to run `rubocop -A` before the first push.
  The constants and the `abilities.rb.tt` template are written in the base's style already.
- **`Rakefile`** (`setup_rakefile`, `RAKEFILE_CONTENT`): Rails' plugin Rakefile plus a
  `Rake::TestTask` `test` (default task), because the line runs `rake test` from the ATOM's root
  and the plugin Rakefile only has the dummy's `app:test`.
- **Behaviour inventory** (`create_behaviour_inventory`): `docs/BEHAVIOUR_INVENTORY.md` with the
  header the `behaviour-inventory` skill keeps (ATOM, release line 3 and the version from
  `lib/<name>/version.rb`, last full audit `none`, seams `none yet`) and its one-paragraph intro,
  no entries.

**The dummy app's database** (thecore_devcontainer#15) — `configure_dummy_database` replaces
Rails' postgresql `database.yml` (named `dummy_*`, no host) with the pilot ATOM's (`mytask`)
shape: server from `PG*` env vars defaulting to `db`, databases `<name>_<env>`.
`force_atom_database_under_database_url` appends the test-database rule to the dummy's
`config/boot.rb`: when `DATABASE_URL` is set it keeps only the server/credentials and forces
`<name>_<RAILS_ENV>`, with `URI` like the App template's test helper (a regex on the path turned a
server-only URL such as `postgres://u:p@db:5432` into `postgres://<name>_test`, dropping the
host). It's in `boot.rb`, as in the pilot, not in `test/test_helper.rb`, so every entry point is
covered (the test helper, `bin/rails db:*`, the `db:test:prepare` subprocess). The test checks the
rule by loading the generated `boot.rb` in a clean `ruby` process. The line's test job unsets
`DATABASE_URL` and uses the `PG*` service anyway.

**A freshly generated ATOM passes the line, untouched** (thecore_devcontainer#21,
thecore_generators#30). The repository starts on `release/3` (`git init -b release/3`), the only
branch that publishes. Verified on 2026-12-06 by running `atom-ci/v3`'s own `ci/bin/lint`,
`ci/bin/test`, `ci/bin/sbom`, `ci/bin/security` and `ci/bin/licences` (as the GitHub nightly) on a
fresh clone of two ATOMs generated against MyTask's real `Gemfile.lock`, with no `--with` and with
`--with=thecore_backend_commons`: all green (the licence gate, report-only, lists the upstream
ATOMs' undeclared licences already tracked in their repositories). The end-to-end tests repeat
lint and test on every run (below).

**Gemspec rewriting reads once, applies one in-memory pass of targeted substitutions, writes
once** — not `createATOM.js`'s own blind "rewrite every line, branch on substring" approach
(verified directly against a real `rails plugin new --full` gemspec, Rails 7.2.3.2, rather than
assumed from the JS original, which predates several Rails releases — the template has moved on
meaningfully: new `homepage_uri` line, different summary/description wording, a real `license`
line; a full-file line-by-line port would silently stop matching several fields), and not one
`gsub_file` call per field either (an early draft did this — 8 separate full read-modify-write
cycles against the same small gemspec file, caught in review as wasted I/O for no benefit; the
one-read/one-write shape now matches `setup_gemfile`'s own single-append design just below it).
The Rails dependency line is replaced by the line's Rails requirement followed by the chosen
dependencies (above), never dropped.

**Three guards catch real, observed collision hazards, all added during review after being
reproduced directly against this very host app's own `vendor/submodules/mytask`**:
- `validate_atom_name!` (the very first task method) restricts `NAME` to
  `/\A[a-z][a-z0-9_-]*\z/` — lowercase, starting with a letter, digits/underscore/hyphen only
  (matching real examples in this ecosystem, including the hyphenated
  `thecore-spot-overrides`). Without it, a space in `NAME` (the exact example text both
  `createATOM.js`'s and this generator's own prompts suggest, "TCP Debugger") word-splits the
  unescaped shell-out in `create_rails_engine` into two arguments, silently creating an engine
  named only the first word while every later step keeps operating on a path nothing actually
  created; a shell metacharacter (`; touch /tmp/pwned`) executes arbitrary commands; and a
  namespaced name (`acme/widget`) desyncs `atom_root` (which uses only `file_name`, `"widget"`)
  from `class_name` (`"Acme::Widget"`, used in the `abilities.rb` template), producing a
  `NameError: uninitialized constant Abilities::Acme` the moment the generated ATOM boots.
  `create_rails_engine` also `Shellwords.escape`s `file_name` regardless, as defense in depth.
- `ensure_atom_does_not_already_exist!` refuses a `NAME` whose `vendor/submodules/<name>`
  directory already exists. Without it, `rails plugin new`'s own `-f` (force) flag suppresses
  Thor's normal file-collision prompt entirely, so `rails generate thecore:atom mytask` in this
  very host app would silently overwrite the real, populated `mytask` submodule's Gemfile,
  gemspec, and `lib/mytask/engine.rb` with freshly-generated plugin-skeleton content.
- `add_gem_to_host_gemfile` checks the host Gemfile for an existing `gem "<name>"` line before
  appending a second one — the identical collision, one layer up: `mytask` is already declared
  there (`gem 'mytask', '~> 3.20'`, resolved from a gem server), and a blind append would leave
  two conflicting entries for the same gem name, which `bundle install`/`bundle exec` then
  refuses outright ("You cannot specify the same gem twice"). Kept as its own explicit check
  rather than relying solely on the `vendor/submodules` guard above, since a Gemfile entry and a
  `vendor/submodules` directory are two independent pieces of state that could in principle
  drift apart (e.g. a submodule removed by hand without touching the Gemfile).

**`prefetch_claude_md` / `fetch_claude_md`** (thecore_generators#22, #41) — `prefetch_claude_md`
reads `thecore`'s `samples/ATOM_CLAUDE.md` into memory right after the guards and the dependency
question, **before** `rails plugin new`, via `Thecore::Generators::SampleFetcher.read_thecore_sample`
(`lib/generators/thecore/sample_fetcher.rb`: `THECORE_SAMPLES_SOURCE`, http(s) via open-uri or a
local directory, blank-safe, trailing `/` dropped); a failure aborts (exit 1) naming the
file/source/error, with nothing written. `fetch_claude_md` writes it as the ATOM's `CLAUDE.md`
later in the run.

This module is **not** shared with `lib/templates/app_template.rb`'s own, separately-maintained
`fetch_thecore_sample` for the App template, even though the two were byte-for-byte identical
before this extraction. An earlier version of this section claimed the reason was
instance_eval/mixin incompatibility — review correctly identified that as wrong: `get`/
`create_file` are public Thor::Actions instance methods, so a module function taking the caller
as an explicit argument works identically from a class instance method and from an
`instance_eval`'d script, exactly like `TtyDetection.real_tty?` already proves. The real reason
is deployment, not syntax, and it's specific to the App template: its primary real-world
invocation is `rails new myapp -m https://raw.githubusercontent.com/.../app_template.rb`, and
Thor's `apply`/`instance_eval` fetches and evaluates *only that one URL's content* — there is no
mechanism for it to also pull in a sibling file from this gem's own repo, and at the moment that
command runs there is no app yet, so nothing has installed `thecore_generators` as a dependency
either. A `require "generators/thecore/sample_fetcher"` inside the template would only work by
accident (a global gem install happening to already be on the load path), not by design — so
the App template keeps its own independent copy. `AtomGenerator`, by contrast, is a normal class
file loaded the ordinary way inside an already-bundled gem, so it has no such constraint and now
calls the shared module directly, `require`d like any other file here.

**`git_init_and_commit`** — `-fG` (`rails plugin new`'s own force+skip-git flags) means no git
repo exists yet at this point. This generator narrows that gap, per ADR 0006, without fully
closing it: a local `git init -b release/3` + one commit (authored as the `--author`/`--email` the
generator just collected, via `-c user.name=.../-c user.email=...` rather than relying on
whatever global git config happens to be present), then `say_status`-logs the exact
`git remote add`/`git submodule add -b release/3` follow-up commands, then the rest of the
pilot's "Changing an ATOM" workflow (move the host `Gemfile` from the `path:` entry to the
published gem once it's out, `bundle update <name> --conservative`, commit `Gemfile.lock` with
the submodule pointer; thecore_devcontainer#15) — worded generically, no GitHub/GitLab
assumption — rather than creating a remote repository or running `git submodule add` itself
(deliberately out of scope, ADR 0006: an irreversible, credential-dependent, cross-boundary
action a human should confirm, matching how `AssociationWiring`'s own cross-boundary dependency
wiring already only *logs* what a human needs to add, never edits a gemspec/Gemfile for them).
The `git commit` call itself is deliberately not `abort_on_failure: true` (unlike `git init`/
`git add` just before it) — a freshly-generated tree always has something to commit in normal
use, but `git commit` failing for any reason at that point shouldn't kill the whole process via
a raw, unexplained `Kernel#abort` when every file this generator actually promises has already
been written successfully. Its result (`run`'s own return value, propagated back out through
`inside`'s block) still gates *which* message gets logged, though — caught in review: an earlier
version dropped `abort_on_failure` but kept logging the "here are your next-steps commands"
message unconditionally, which would misinform a developer about a commit that actually failed
for a real reason (not just "nothing to commit"). A failed commit now logs a distinct warning
instead of the next-steps message.

**Prompts fall back to non-interactive behavior on more than just an explicit `--non-interactive`
flag** — `effectively_non_interactive?` (used by `validate_non_interactive_options!`,
`required_field`, and `collect_dependencies` alike) also treats "no real TTY behind
stdin/stdout" as non-interactive, via the shared `Thecore::Generators::TtyDetection.real_tty?`
(`lib/generators/thecore/tty_detection.rb`) — a small module extracted during this ticket's own
review after it turned out `AssociationWiring`'s existing `interactive_association_prompt?` (a
named invariant in this gem's own `docs/agents/model-and-migration-generators.md`) had already implemented the identical
condition independently; both now share one implementation rather than two that could silently
drift apart. Without this fallback, a caller with no real TTY (CI, a shelled-out child process)
that simply forgot `--non-interactive` would hit `required_field`'s `ask`-in-a-loop, which spins
forever re-prompting a stream that can never supply input — Thor's `ask` returns `nil`
immediately on a closed/EOF stdin, so the validator never passes and the loop never exits.
Unlike `AssociationWiring`'s equivalent fallback (a sensible default, `has_many`, with no data
lost), there's no sensible default for `thecore:atom`'s free-text fields, so the TTY-detected
case routes through the same "missing flags" abort path `--non-interactive` explicitly triggers,
rather than silently inventing placeholder text.

**Testing** (`test/generators/thecore/atom_generator_test.rb`) is `Rails::Generators::TestCase`
like every other generator here — but its `destination` is deliberately **not** under this gem's
own `tmp/` (unlike every sibling test file): `create_rails_engine`'s nested `bundle exec rails
plugin new` shell-out hits the exact same "`Rails::AppLoader.exec_app` walks *up* the directory
tree from cwd looking for a `bin/rails` to delegate to" trap `test/templates/app_template_test.rb`
already documents and hit directly while writing thecore_generators#17 — this gem lives nested
under the host backend repo, which has its own `bin/rails` a few directories up, and a
`destination_root` under this gem's own `tmp/` would silently delegate into the *host app's*
`bin/rails` instead of running `plugin new` generically (reproduced directly while writing this
generator: the exact same `bootsnap/setup` `LoadError` symptom). The fix is the same one that
ticket already established: `destination` under the system tmp dir (`Dir.tmpdir`, outside any
Rails app's ancestry, so the walk-up finds nothing to delegate to) rather than a manually-set
`BUNDLE_GEMFILE` — the test process's own `BUNDLE_GEMFILE` (set by the outer `bundle exec rake
test` invocation) is already inherited by the shelled child process without any extra test-side
plumbing, since `Thor::Actions#run`'s `system` call inherits the parent process's environment by
default. `setup` also writes a minimal stub `Gemfile` at `destination_root` (a real host app
always has one; `Rails::Generators::Actions#gem`'s own `append_file_with_newline` call in
`add_gem_to_host_gemfile` errors on a missing file otherwise) and pre-creates `vendor/submodules`
(the generator's own first guard check requires it). Only 4 of the file's 19 tests (5 with
`THECORE_REAL_SAMPLES_DIR` set) reach `create_rails_engine`'s real `rails plugin new` subprocess
(the fourth runs it from a host-shaped directory with a standard `bin/rails`, in `Dir.tmpdir`, to
prove the absolute path, GEN-040):
the guard, `--gem-host`, `--with` rejection and `CLAUDE.md`-fetch-failure tests fail before it,
and the prompt tests and the missing-rubocop test build an `AtomGenerator` instance
directly and call the one method under test (`collect_dependencies` with `ask` and
`TtyDetection.real_tty?` stubbed, `autocorrect_lint` with `Gem.loaded_specs` stubbed), the same pattern `AssociationWiring`'s own test file established. The fast
`--with` tests use a hand-written host lockfile (`write_host_lockfile!`: thecore_backend_commons
3.16.0 → thecore_auth_commons → devise, cancancan). The two end-to-end tests (no `--with`, and
`--with=thecore_backend_commons` with a private `--gem-host`, whose host lockfile is this gem's own
resolved `Gemfile.lock`) assert the files, then `assert_generated_atom_passes_line_test` runs what
the line's lint and test jobs run: `bundle exec rubocop` on the line's base (this gem's bundle
pins `rubocop 1.93.0` / `rubocop-rails 2.38.0`, the line's versions; the base is downloaded from
`raw.githubusercontent.com`), then in the ATOM's own bundle `bundle install`, `RAILS_ENV=test
bin/rails db:create` in `test/dummy` (what the next steps print, #55) and `bundle exec rake test`, requiring runs with no failure and no
skip, and the JUnit report with `JUNIT_REPORT_DIR`. Ruby files are compared with
`assert_ruby_file`, which turns single quotes into double ones: rubocop's autocorrect decides the
quoting. So they need network and the same PostgreSQL as this gem's dummy app (`db`, or whatever
`DATABASE_URL`/`PG*` name); with the gems already installed the file runs in about 30 seconds.
Running it in a container as a non-root user whose `GEM_HOME` isn't writable, point `GEM_HOME` at
a writable gem path too, or the ATOM's `bundle install` fails writing the gems' executables.
