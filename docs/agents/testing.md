# Test infrastructure

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (test infrastructure, Postgres-only dummy app, key test files, pins). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

Tests use a `Rails::Generators::TestCase`-based harness against the `test/dummy` Rails app
included in this repo (needed to exercise generators the way a real host app would — file
placement, migration paths, etc.).

**Postgres-only.** PostgreSQL is the only DB target of every Thecore gem and host app, so
`test/dummy` runs on it too — never SQLite (no `sqlite3` gem; the Gemfile carries `pg`).
`test/dummy/config/database.yml` is `adapter: postgresql` (host/port/user/password from
`PGHOST`/`PGPORT`/`PGUSER`/`PGPASSWORD`, defaulting to `db`/`5432`/`postgres`/`postgres`), with
databases `thecore_generators_{development,test,production}`. Because `DATABASE_URL` overrides
`database.yml` and the devcontainer points it at the host app's **dev** DB, `test/dummy/config/boot.rb`
rewrites `DATABASE_URL`'s database name to `thecore_generators_<RAILS_ENV>` (keeping its
server/credentials) whenever it is a `postgres*` URL — done in `boot.rb`, not `test_helper.rb`,
so every entry point (`bin/rails db:*`, the `db:test:prepare` subprocess) is covered and a test
run can never touch the host app's database. Same pattern as `myapp`/`model_driven_api`. No need
to unset `DATABASE_URL` any more.

One-time setup (creates `thecore_generators_test` on the configured server):

```bash
bundle install
(cd test/dummy && RAILS_ENV=test bin/rails db:create)
```

```bash
bundle exec rake test
bundle exec ruby -Itest test/generators/thecore/model_generator_test.rb   # single file
```

Key test files (every test name starts with the Behaviour inventory entry ids it covers,
`GEN-0xx`):

- `test/generators/thecore/generator_hook_test.rb` — the `:thecore` ORM hook (GEN-001, GEN-002,
  GEN-012).
- `test/generators/thecore/exit_status_test.rb` — guard errors exit 1 through `Klass.start`, as
  `bin/rails generate` runs them (`test/support/exit_status.rb`).
- `test/generators/thecore/cli_options_test.rb` — unknown options, `--non-interactive` on the action
  generators, plain `--atom` names.
- `test/generators/thecore/action_locale_entries_test.rb` / `action_targets_test.rb` — the action
  generators' locale entries, starter JS and the ATOM `thecore_ui_rails_admin` check.
- `test/tasks/check_practices_checks_test.rb` — Scaffold Files, Models, unreadable locale files.
- `test/tasks/check_practices_reloadable_test.rb` — classes extended in `after_initialize`, in the
  audit and with the file run alone by plain `ruby`. `test/fixtures/reload_probe` is the scratch app
  that `association_wiring_test.rb` boots and reloads.

- `test/generators/thecore/workspace_context_test.rb` — ATOM detection edge cases.
- `test/generators/thecore/model_generator_test.rb` / `migration_generator_test.rb` — placement,
  ATOM redirection, `--atom=NAME` override.
- `test/generators/thecore/root_action_generator_test.rb` /
  `member_action_generator_test.rb` / `collection_action_generator_test.rb` — same
  placement/ATOM/`--atom=NAME` pattern for `thecore:root_action`/`thecore:member_action`/
  `thecore:collection_action`, plus name validation and the idempotent-rerun/broadened
  locale-file cases specific to `CompanionFiles`.
- `test/generators/thecore/atom_generator_test.rb` — `thecore:atom`'s guards (an invalid or
  shell-unsafe name, an existing `./<name>`, a Rails app as destination, missing `--non-interactive`
  flags, an invalid `--forge` or `--gem-host`, a `--with` name the `--lockfile` doesn't resolve or a
  missing lockfile — none of these reach the real `rails plugin new` subprocess), the prompts,
  `rubocop_command` and the missing-rubocop fallback (generator instance built directly, one method
  called), the `thecore-atom` executable run offline in its own process, and two end-to-end
  generations (GitHub, no `--with`; GitLab, `--with=thecore_backend_commons` and a private
  `--gem-host`) that assert the files and then run the generated ATOM the way the ATOM CI line's lint
  and test jobs do. These need the network (the ATOM's `bundle install`, the line's rubocop base by URL when linting as CI does).
  See `docs/agents/atom-generator.md` for why its `destination` isn't under this gem's own `tmp/`.
- `test/generators/thecore/repo_files_test.rb` — the standard `database.yml` naming rule (rendered
  in a clean process from Workspace, git and lone folders), forges, the gem shipping every repo file.
- `test/generators/thecore/trusted_publisher_test.rb` — what a new RubyGems ATOM's author registers on
  RubyGems, and the wording when `--url` is not a GitHub repository (GEN-086).
- `test/generators/thecore/line_rubocop_test.rb` — the gem's copy of the line's rubocop base against the
  line's (network), and the offline autocorrect's config.
- `test/generators/thecore/workspace_layout_test.rb` — `atoms_dir`, the outside-a-Workspace error, ATOM
  worktrees. `host_bundle_test.rb` — which ATOMs an app's lock resolves.
- `test/generators/thecore/generated_lint_test.rb` — a real new app and a real new ATOM
  (`test/support/whole_repo_lint.rb`), linted whole with the gem's copy of the line's cops, no autocorrect,
  after each action, model and migration generator: a generator also edits files it didn't create (GEN-084). `model_fixture_test.rb` — a new model's fixture loaded into PostgreSQL with its foreign keys
  (GEN-085).
- `test/generators/thecore/action_visibility_test.rb` — the generated actions loaded by the real
  rails_admin, in their own process (`test/support/action_visibility.rb`), so this suite's never has it.
  With real users in a real app: S3 (`test/support/generated_actions_app.rb`, copied into the app).
- `test/support/check_practices_fixtures.rb` — shared fixture-writing/cleanup/task-invocation
  helpers (`write_fixture`, `register_cleanup_for`, `snapshot_existing_file!`,
  `register_action_fix_cleanup!`, `invoke_task`/`invoke_with_argv`) for both
  `check_practices_task_test.rb` and `check_practices_actions_test.rb` — the only test files in
  this gem that mutate `test/dummy` directly rather than a `Rails::Generators::TestCase` tmp
  `destination_root`.
- `test/tasks/check_practices_task_test.rb` — invokes `Rake::Task["thecore:check_practices"]`
  in-process, covering the task contract (text and `--json` output, exit 1 only on errors) and the
  scope; previously also Scaffold Files + Models: both context types, `--atom=NAME` scoping and
  its unknown-atom error, the ADR 0001/0004 model-check rescoping (zero violations for a
  concern-less model, orphan include, missing marker), text vs. `--json` output shape, and the
  exit-code contract.
- `test/tasks/check_practices_actions_test.rb` — same in-process pattern, covering the Actions
  check + `--fix`: action-file markers (never fixable), missing companion view/JS/SCSS fixed
  via the real Root/Member/Collection generator's own template. Root vs. Member is proven by
  distinct rendered *content* (`fetch(url` vs. XHR); Collection's own companions are
  deliberately byte-identical to Root's by design (see `CollectionActionGenerator`'s own
  section in `docs/agents/action-generators.md` — content can't distinguish them), so that fix is instead proven by asserting
  `ACTION_GENERATOR_CLASSES["collection_action"]` resolves to `CollectionActionGenerator`
  directly (`collection_action`'s companions became fixable at all in thecore_generators#21,
  closing the gap this test file covered as "never fixable" before that), an existing companion
  with a missing marker left untouched by `--fix`, the require-line and locale-entry fixes
  (generic across all three kinds), `--atom=NAME` scoping a fix to inside that ATOM, and two
  regression tests added during thecore_generators#14's own review: a
  host-app fix staying in the host app even when the process's own `Dir.pwd` is `Dir.chdir`'d
  into an unrelated fixture ATOM first, and a companion shared by two action kinds with the
  same action name being fixed once without tripping Thor's file-collision prompt.
- `test/generators/thecore/association_wiring_test.rb` — interactive/non-interactive cardinality
  prompt, idempotent re-runs, cross-boundary logging, header-comment presence, polymorphic and
  missing-target skips, the `model_concerns` registration, booted and reloaded in a scratch app (`app/models/post.rb` is written in
  `setup`: a target found nowhere is not wired). `--flags` go in the options array (Thor drops
  them from the arguments array). Builds generator
  instances directly (`Thecore::Generators::MigrationGenerator.new`/`ModelGenerator.new`) rather
  than using `run_generator`, since it exercises both host classes' independent
  `create_migration_file` overrides in the same file.
- Rails line: the gemspec requires `rails >= 8.1, < 8.2` (the ATOM CI line's, thecore ADR 0012),
  so `rails new`/`rails plugin new` in the template and ATOM tests generate 8.1 apps and ATOMs.
  Rails 7.2 is no longer supported (until 3.19.x the gemspec accepted `railties >= 7.2`).
- Bundle: `gemspec` + `pg`, `minitest`, `minitest-reporters`, and `rubocop` 1.93.0 /
  `rubocop-rails` 2.38.0 (the ATOM CI line's pins, for the `thecore:atom` lint check), and
  `rails_admin` (`require: false`, unlocked 3.x as a new app resolves it, for GEN-081). No other
  ATOM: the Dummy app has no Devise, CanCanCan, `User` or `Ability` (thecore ADR 0014). The App
  template's `cable.yml` is compared byte for byte with `thecore_backend_commons`' installer
  template read from its `release/3` on GitHub. Child `rails new` processes run with
  `BUNDLE_GEMFILE=Bundler.default_gemfile`, so in the line's test job they get its
  `Gemfile.atom-ci` (the one with SimpleCov, which the job's `RUBYOPT` starts in every Ruby process).
- Pin note: `minitest` is pinned to `~> 5.25`, like the other ATOMs' suites (Rails' test runner
  breaks on Minitest 6).
- Opt-in seam, defined only when its variable is set (the default suite has no skips): S3
  (`THECORE_REAL_INSTALL=1`, the App template's real installer chain, `docs/agents/app-template.md`).
  The generated app bundles `thecore_generators ~> <this minor>` and generates actions with it: before a
  version is published, and after every template change, build this checkout's gem and install it where
  the app's bundle looks (`gem install --force --ignore-dependencies`, with `-i` when `BUNDLE_PATH` is set).
- Offline proof: `test/support/offline.rb`, preloaded with `RUBYOPT=-r...` into every `rails new` and
  `thecore-atom` the tests start, makes every TCP connection of those processes and their children
  fail and writes it to `OFFLINE_LOG`: the tests require that file not to exist (#57: generating fetches
  nothing, and doesn't try).
- Workspace layout: generator test destinations are `tmp/generator_test/<name>/apps/host`, so their
  ATOMs (`AtomFixture`) are `tmp/generator_test/<name>/atoms/<atom>`; the check_practices tests run in
  test/dummy, outside a Workspace, so `WorkspaceAtomsStub` answers `WorkspaceContext.atoms_dir` with
  `tmp/check_practices_workspace/atoms` for each test, and `build_atom_fixture!` lists the ATOM in a
  `test/dummy/Gemfile.lock` (`bundled: false` leaves it out).

Local runs in the devcontainer: the end-to-end `thecore:atom` tests run the very commands the generated
ATOM's next steps and `CLAUDE.md` print, `(cd test/dummy && env -u DATABASE_URL RAILS_ENV=test bin/rails
db:create)` and `env -u DATABASE_URL bundle exec rake test`, which create and use `<atom>_test` on the
`PG*` server also under a `DATABASE_URL` (#55; the line's test job unsets it too). Their
child `bundle exec` processes run outside this gem's bundle path (`Bundler.with_unbundled_env`), so
this gem's bundle must also be installed where they look (`env -u BUNDLE_APP_CONFIG bundle install`
once).
