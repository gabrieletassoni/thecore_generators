# ATOM generator

`thecore:atom` (`Thecore::Generators::AtomGenerator`, `lib/generators/thecore/atom/atom_generator.rb`,
thecore_generators#20/#30/#57, ADR 0006 partially superseded by ADR 0012 in thecore) and its
`thecore-atom` executable. `CLAUDE.md` points here; keep this file accurate whenever the behaviour it
describes changes. Behaviour inventory: GEN-036..GEN-053, GEN-075, GEN-076, GEN-086.

## Content only, outside any app (#57)

Since 3.24.0 the generator writes the **content** of a new ATOM in `<destination_root>/<name>` and
nothing else: no git repository, no forge project, no host Gemfile entry, nothing fetched (the
`CLAUDE.md` and every CI and lint file come from this gem, `Thecore::Generators::RepoFiles`). The
Thecore Workspace's `thecore-workspace add-atom --new` runs it in the Workspace's `atoms/`, then
makes the repository on `release/3`, the forge project and the links:

```bash
cd <workspace>/atoms
thecore-atom my_atom --non-interactive --summary="..." --description="..." --author="..." \
  --email=dev@example.com --url=https://github.com/OWNER/my_atom --forge=github \
  [--gem-host=<private gem server host>] [--with=thecore_backend_commons --lockfile=../apps/<app>/Gemfile.lock]
```

`rails generate` needs a Rails app, so `exe/thecore-atom` (the gem's executable) starts the generator
with the current directory as destination root. From a Rails app's root (`bin/rails g thecore:atom`)
the generator refuses (`ensure_not_inside_an_app!`, GEN-075): the ATOM would land inside the app.

Task order: `validate_atom_name!`, `ensure_not_inside_an_app!`, `ensure_atom_does_not_already_exist!`
(`./<name>`), `validate_gem_host!`, `validate_non_interactive_options!` (also `--forge`), then
`collect_metadata` (the five fields and the forge, asked interactively), `collect_dependencies`,
`create_rails_engine`, and the file steps below; `print_next_steps` last.

**The engine** (`create_rails_engine`): the railties running the generator, with the running Ruby
(`Gem.ruby` + `Gem.bin_path("railties", "rails", Rails::VERSION::STRING)`), run `rails plugin new
<absolute path> -fG --skip-gemfile-entry --skip-hotwire --full --database=postgresql --skip-ci
--skip-bundle` from the destination root: the absolute path keeps the engine in place also when a
`bin/rails` above delegates (#41), `--skip-bundle` keeps the network out (the ATOM bundles at its first
`bundle install`). The name is restricted to `NAME_PATTERN` and Shellwords-escaped.

**The Dummy app's database** (`configure_dummy_database`): the Workspace's standard `database.yml`
(`RepoFiles.database_yml`, the same as a host app's, `docs/agents/app-template.md`), so its databases
are `<atom>_dev`/`<atom>_test` after the ATOM's folder under `atoms/` (or its git work tree in CI),
on the server of the `PG*` variables.

**CLAUDE.md** (`create_claude_md`, `RepoFiles.atom_claude_md`): the slim one, what the ATOM is (its
summary), its commands, its CI and publishing; the working rules are the Workspace's.

**A minimal ATOM on the ATOM test standard** (thecore_generators#30, ADR 0012 in `thecore`, which
partially supersedes ADR 0006). The generated ATOM depends only on what its author asks for, and
its CI is the shared ATOM CI line `atom-ci/v3` (ADR 0011) from the first commit.

- **Dependencies** (`collect_dependencies`, a task method that runs before `rails plugin new`, so a
  wrong name creates nothing): `--with=<atom,...>` (always used when given, even interactively), or
  the prompt `DEPENDENCIES_PROMPT` ("Thecore ATOMs this ATOM depends on (comma separated, empty for
  none):"), asked again after an error until every name resolves. `resolve_dependencies` reads a
  host app's `Gemfile.lock` (`--lockfile`, relative to the current directory, default
  `Gemfile.lock`; in a Workspace e.g. `../apps/<app>/Gemfile.lock`), parsed by `HostBundle.specs`, which also
  takes a lock with a PATH block outside a bundle (`Bundler::LockfileParser` alone raises there): a name it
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
  the first-party proprietary licence (`RepoFiles::PROPRIETARY_LICENCE`), `MIT-LICENSE` deleted and dropped from `spec.files`.
  `lib/<name>.rb` gets a `require` per chosen ATOM (`setup_gemfile`).
- **Gemfile** (`setup_gemfile`, rewritten whole): `source "https://rubygems.org"`, `gemspec`, then
  `DEV_TEST_GEMS` (`pg`, `minitest ~> 5.25` because Rails' runner breaks on Minitest 6,
  `minitest-reporters ~> 1.8` for the JUnit report). The one addition is `private_sources`: a
  chosen ATOM the host resolves from a gem server other than RubyGems gets a `source "<server>" do
  gem "<name>" end` block, since the ATOM's own bundle has no other source for it.
- **Dummy app host pieces** (`configure_dummy_host_app`), only when `needs_dummy_host_pieces?`:
  the chosen ATOMs' closure in the host's resolution (`dependency_closure`, their dependencies
  followed through the lockfile) includes `devise` or `cancancan`. Then the dummy gets a host
  app's empty `Ability`, Devise's ORM hook initializer, `ApplicationCable::Connection`/`Channel`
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
- **CI** (`create_ci_files`, `RepoFiles.atom_ci`): only the thin caller of the line for the
  `--forge`. GitHub, `.github/workflows/gempush.yml` ("ATOM CI"): `push`, `pull_request` to
  `release/3`, `schedule` `0 4 * * *` (the nightly, 05:00 Europe/Rome in winter) and
  `workflow_dispatch`, `contents: write` and `id-token: write` (the line's publish job asks for it:
  GitHub refuses a run whose caller grants less), one job `uses:
  gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3` with `publish-target:
  rubygems`, `licence-gate: blocking` and no secret (trusted publishing: `print_next_steps` adds
  `TrustedPublisher.pending` (`trusted_publisher.rb`), the pending trusted publisher to register and the
  `rubygems-owner` to add before the first release, GEN-086), or with a `--gem-host`
  `publish-target: https://HOST/` and `RUBYGEMS_AUTH_TOKEN: ${{ secrets.GEMS_REPO_CREDENTIALS }}`
  (the workflow's secret is the publish target's key, whatever its name). GitLab, `.gitlab-ci.yml`:
  `include: remote:` of the line's `ci/versions.yml` and `ci/gitlab/atom-ci.yml`,
  `ATOM_CI_PUBLISH_TARGET` `rubygems` or `https://HOST/`, `ATOM_CI_LICENCE_GATE: blocking`; its
  nightly is a pipeline schedule the Nightly watcher creates (ADR 0018). Plus `.coverage-floor.yml`
  (line 71, branch 100, `RepoFiles::COVERAGE_FLOORS`: what a fresh ATOM measures on the line, rounded down;
  71.42% line, because `lib/<name>/version.rb` loads with the gemspec before SimpleCov starts); raised by
  hand, never lowered.
- **Lint files** (`create_lint_files`, `LineRubocop.files`): `.rubocop.yml` inheriting
  `https://raw.githubusercontent.com/gabrieletassoni/thecore/atom-ci/v3/ci/rubocop.yml` (no
  `.rubocop_todo.yml`: a new ATOM has no offences to freeze) with `Gemspec/RequireMFA` off (the
  line pushes to a private gem server with its API key, which an MFA-required gem refuses without a
  one-time password; RubyGems' trusted publishing would accept it, the cop is off for every ATOM alike),
  `.rubocop` with `--ignore-parent-exclusion`, and `.gitignore` (`GITIGNORE_CONTENT`:
  `Gemfile.lock`, build and dummy runtime files, `/.env*` and `/test/dummy/config/*.key`
  (thecore_generators#43), then `RepoFiles.gitignore_block`: the Workspace's `/Gemfile.workspace*`,
  `.rubocop-https*` and the files the line's scripts write locally; `rails plugin new -G` writes none). No `config/brakeman.ignore` or
  `.bundler-audit.yml`: they are added only when a finding is accepted.
- **Lint-clean output**: Rails' templates follow its omakase style (double quotes, spaces inside
  array brackets, no frozen-string comment), about 140 offences against the line's base.
  `prepare_sources_for_lint` fixes what rubocop can't autocorrect (a doc comment from `--summary`
  on the top-level module, a comment in the empty engine route block); `autocorrect_lint` then runs `rubocop -A --format quiet` in the ATOM (`rubocop_command`, `LineRubocop.autocorrect`): the running bundle's
  (`BUNDLE_GEMFILE=<Bundler.default_gemfile> bundle exec rubocop`, this gem's in its tests) when it
  has `rubocop` and `rubocop-rails`, else the installed gems' (the line's `RUBOCOP_VERSION` when
  installed, outside any bundle: `env -u BUNDLE_GEMFILE -u RUBYOPT ruby <rubocop>`), the dev
  image's when run by `thecore-workspace add-atom --new`. Its `--config` is a temporary copy of the
  ATOM's `.rubocop.yml` that reads the line's base from this gem (`repo_files/line_rubocop.yml`, compared
  with the line's by `line_rubocop_test.rb`) instead of its URL, so nothing is downloaded. Without rubocop,
  or when offences remain, it logs a yellow `lint` status.
  The constants and the `abilities.rb.tt` template are written in the base's style already.
- **`Rakefile`** (`setup_rakefile`, `RAKEFILE_CONTENT`): Rails' plugin Rakefile plus a
  `Rake::TestTask` `test` (default task), because the line runs `rake test` from the ATOM's root
  and the plugin Rakefile only has the dummy's `app:test`.
- **Behaviour inventory** (`create_behaviour_inventory`): `docs/BEHAVIOUR_INVENTORY.md` with the
  header the `behaviour-inventory` skill keeps (ATOM, release line 3 and the version from
  `lib/<name>/version.rb`, last full audit `none`, seams `none yet`) and its one-paragraph intro,
  no entries.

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

**Testing** (`test/generators/thecore/atom_generator_test.rb`) is `Rails::Generators::TestCase`, with
its `destination` at `<Dir.tmpdir>/thecore_generators_atom_test/atoms`, a Workspace's `atoms/`, so the
generated Dummy app's databases are named after the ATOM, and outside any Rails app's tree: railties'
`exe/rails` walks up from cwd looking for a `bin/rails` to delegate to, and this gem may be checked
out inside a host app. The guard, `--gem-host`, `--forge`, `--with` rejection and prompt tests fail
or stop before `rails plugin new`; the prompt, `rubocop_command` and missing-rubocop tests build an
`AtomGenerator` instance and call the one method under test with `ask`, `TtyDetection.real_tty?`,
`Gem.loaded_specs` or `Gem::Specification.find_all_by_name` stubbed. The `--with` tests use a
hand-written host lockfile (`write_host_lockfile!`: thecore_backend_commons 3.16.0 →
thecore_auth_commons → devise, cancancan) at the Workspace's `apps/host/Gemfile.lock`. The
`thecore-atom` test runs the executable in its own process with `test/support/offline.rb` preloaded
(every TCP connection refused and logged) and an empty rubocop cache: the ATOM is generated whole and
autocorrected, and the log of connection attempts is empty. The two end-to-end tests (GitHub with no `--with`;
GitLab with `--with=thecore_backend_commons` and a private `--gem-host`) assert the files, then
`assert_generated_atom_passes_line_test` runs what the line's lint and test jobs run: `bundle exec
rubocop` on the line's base (this gem's bundle pins the line's versions), then in the ATOM's own
bundle the commands its next steps and `CLAUDE.md` print (`bundle install`,
`RepoFiles::ATOM_CREATE_TEST_DATABASE`, `RepoFiles::ATOM_RUN_TESTS`), with a `DATABASE_URL` of an unreachable
server set to prove that they never use it (#55), requiring runs with no failure and no skip, and the JUnit report with `JUNIT_REPORT_DIR`. Ruby
files are compared with `assert_ruby_file`, which turns single quotes into double ones: rubocop's
autocorrect decides the quoting. They need the network (the ATOM's bundle) and PostgreSQL (`PG*`).
Running it in a container as a non-root user whose `GEM_HOME` isn't writable, point `GEM_HOME` at a
writable gem path too, or the ATOM's `bundle install` fails writing the gems' executables.
