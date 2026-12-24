# CLAUDE.md — thecore_generators

Rails-native generators for Thecore 3 apps and ATOMs. It hooks Rails' own `rails generate model`/`migration` (registered as the `:thecore` ORM by `ThecoreGenerators::Railtie`), adds `thecore:root_action`/`member_action`/`collection_action`/`atom` generators (the last also as the `thecore-atom` executable), the `rails thecore:check_practices` audit and the `rails new -m` App template, which write content only for the Thecore Workspace layout (`apps/`, `atoms/`, `worktrees/`; repos, links and forges are `thecore-workspace`'s), so the Thecore conventions are the same from a terminal or from the [Thecore VS Code extension](https://github.com/gabrieletassoni/thecore_code_extension). Design: ADR [0002](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0002-thecore-generators-gem-and-generator-hook-mechanism.md), [0001](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0001-application-record-defaults-over-generated-concerns.md) and [0003](https://github.com/gabrieletassoni/thecore/blob/release/3/docs/adr/0003-migration-driven-inverse-association-wiring.md) in the `thecore` repo.

## Where things are

```
lib/thecore_generators/       railtie.rb (ORM registration + rake tasks), check_practices.rb, reloadable_extensions.rb (also run alone by the ATOM CI line), version.rb
lib/generators/thecore/       workspace_context.rb, host_bundle.rb, atom_aware.rb, exit_on_failure.rb, association_wiring.rb, concern_module.rb, model_concerns_initializer.rb, companion_files.rb, locale_files.rb,
                              action_companion.rb, lint_ready.rb, unresolved_fixture.rb, tty_detection.rb, repo_files.rb + repo_files/ (the files a new repo gets), trusted_publisher.rb, line_rubocop.rb,
                              app_template_settings.rb,
                              model/, migration/, root_action/, member_action/, collection_action/, atom/
lib/templates/app_template.rb the `rails new -m` App template
exe/thecore-atom              `thecore:atom` outside any Rails app
lib/tasks/                    thecore:check_practices rake task
test/                         dummy/ (PostgreSQL Rails app), generators/, tasks/, templates/, support/, fixtures/
docs/BEHAVIOUR_INVENTORY.md   Behaviour inventory (thecore ADR 0013) and Optional integrations (ADR 0014)
```

## Read before working on…

| Topic | File |
| --- | --- |
| Model/migration hook, `WorkspaceContext`, `AtomAware`, concern flags, `AssociationWiring`, key invariants | `docs/agents/model-and-migration-generators.md` |
| `CompanionFiles`, `ActionCompanion`, Root/Member/Collection action generators | `docs/agents/action-generators.md` |
| `thecore:atom` (`AtomGenerator`, `thecore-atom`), `RepoFiles`, `LineRubocop` | `docs/agents/atom-generator.md` |
| `thecore:check_practices` (`Thecore::CheckPractices`, `--fix`) | `docs/agents/check-practices.md` |
| App template (`rails new -m`, its switches, the files it writes, S3) | `docs/agents/app-template.md` |
| Test infrastructure, key test files, pins | `docs/agents/testing.md` |
| Who consumes this gem (backend Gemfile, VS Code extension) | `docs/agents/consumers.md` |
| Security scanning (CodeQL, secret scanning, Dependabot) | `docs/agents/security-scanning.md` |
| Issue tracker, triage labels, domain docs | `docs/agents/issue-tracker.md`, `triage-labels.md`, `domain.md` |

## Key invariants and gotchas

- **Never reimplement ActiveRecord's own generator logic.** Every override calls `super` first (or last, for placement-only overrides like `db_migrate_path`) and adds behavior on top ("hook, don't fork", ADR 0002).
- **`Dir.pwd` cannot be trusted for ATOM detection from a spawned child process**: any caller that shells out to `rails generate` (CI, an editor extension, a rake task) must pass `--atom=NAME` explicitly.
- **Always pass `--non-interactive` from a non-interactive caller**; the TTY guard in `AssociationWiring` is a fallback, not the contract.
- **Never hand-edit the generated section of a per-model concern** (below `HEADER_COMMENT`): a later generator run may append into it again.
- Every Ruby file the action, model and migration generators write passes the ATOM CI line's cops without `rubocop -A` (GEN-084, `generated_lint_test.rb`). `LintReady` does it for what Rails' own templates and `lib/generators/thecore/model/templates/*.tt` write. The files they edit (`engine.rb`, `config/application.rb`) count too: the test lints the whole repo after each generator.
- The Gemfile holds only `gemspec` and dev/test gems; the Dummy app bundles no other ATOM (thecore ADR 0012/0014). A test that needs another gem's behaviour belongs in that gem's suite.
- Every generator class `extend`s `Thecore::Generators::ExitOnFailure` (`exit_on_failure.rb`): a guard's `Thor::Error` prints its message and exits 1 (#32); callers (the VS Code extension) treat a non-zero exit as a failure. A new generator class extends it too.
- Thor task methods must be defined directly in each generator class body, never moved into an included module (Thor only discovers methods defined there).
- Any test that invokes a rake task in-process must rescue `SystemExit`.
- A generator test that shells out to `rails new`/`rails plugin new` must not run under this repo (or the host backend) tree: `exe/rails` walks up to the nearest `bin/rails`.
- Only raise a Gemfile floor in the App template to a version already published on RubyGems; an ATOM is pinned `~> MAJOR.MINOR` only (the line's pins job).
- The generators fetch nothing: what they write ships in the gem (`lib/generators/thecore/repo_files/`), and the tests run every `rails new`/`thecore-atom` with `test/support/offline.rb` preloaded to prove it: no connection may even be attempted. `repo_files/line_rubocop.yml` is the line's `ci/rubocop.yml`, for the offline autocorrect: a test compares the two.
- Details and reasons for all of these: `docs/agents/model-and-migration-generators.md` and the topic files above.

## Tests

**Postgres-only**, never SQLite: `test/dummy` runs on PostgreSQL (`PG*` env vars, default `db`/`5432`/`postgres`/`postgres`), and `test/dummy/config/boot.rb` forces the database to `thecore_generators_<RAILS_ENV>`, so a run never touches the host app's DB. The Gemfile holds only `gemspec` and the dev/test gems: `pg`, `minitest ~> 5.25`, `minitest-reporters`, and `rubocop` 1.93.0 / `rubocop-rails` 2.38.0, pinned to the ATOM CI line's `ci/versions.yml` for the `thecore:atom` end-to-end tests (move them with the line), and `rails_admin` (never required in the suite's process) for the generated actions. Every runtime dependency, Rails included (`>= 8.1, < 8.2`), is in the gemspec. `Gemfile.lock` is never committed. The default suite has no skipped tests; the opt-in seams below are defined only when their variable is set. The `thecore:atom` end-to-end tests (the generated ATOM's own `bundle install`) and the comparisons of the App template's `cable.yml` and of the line's rubocop base need the network; generating itself never does.

```bash
bundle install
(cd test/dummy && RAILS_ENV=test bin/rails db:create)                      # one-time
bundle exec rake test
JUNIT_REPORT_DIR=tmp/junit bundle exec rake test                           # + JUnit XML, as CI does
bundle exec ruby -Itest test/generators/thecore/model_generator_test.rb   # single file
THECORE_REAL_INSTALL=1 bundle exec ruby -Itest test/templates/app_template_test.rb -n /installers/  # S3, real installer chain
```

New behaviour starts as `confirmed` entries in `docs/BEHAVIOUR_INVENTORY.md` (thecore ADR 0013), with tests whose names start with the entry id, in the same commit as the code. No code for a gem outside the gemspec's dependency closure (thecore ADR 0014): see the inventory's Optional integrations table. Every change gets tests; keep `CLAUDE.md` or the `docs/agents/` file it points to accurate whenever the behaviour it describes changes. Details: `docs/agents/testing.md`.

## CI and release

`.github/workflows/gempush.yml` is only a thin caller of the ATOM CI line,
`gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3` (thecore ADR 0011; the line's
README on that branch is the reference). At every push and pull request, nightly (05:00
Europe/Rome, `schedule:`) and at release, the line runs:

- **lint**: rubocop and rubocop-rails at the versions pinned in the line's `ci/versions.yml`, on
  `.rubocop.yml`, which inherits the line's `ci/rubocop.yml`. `.rubocop_todo.yml` freezes the
  offences of 2026-12-06: new code may not add any, and nobody mass-autocorrects.
- **test**: the suite above on PostgreSQL, with SimpleCov line + branch coverage; it fails below
  `.coverage-floor.yml`, which is raised by hand only (after each Behaviour inventory seam lands).
- **security**: bundler-audit (blocking at release and nightly); brakeman is skipped, since the gem
  has no `app/`. Accepted findings go in `.bundler-audit.yml` (each with an expiry and a note);
  there are none today.
- **sbom**: the gem SBOM (CycloneDX JSON 1.7) and its `.sha256`.
- **practices**: this gem's own reloadable classes check (thecore ADR 0020), report-only for now.
- **licences**: the licence gate on the SBOM, **blocking** (`licence-gate: blocking`).

When the ATOM CI line's versions or jobs change, move `RepoFiles`' constants and templates and `repo_files/line_rubocop.yml` with it
(`docs/agents/app-template.md`). Release: bump `lib/thecore_generators/version.rb` (currently `3.25.0`) and `CHANGELOG.md`, and push
to `release/3`. The line's publish job runs only on `release/3`, only when every job above is green
and only for a version with no tag yet: it verifies the SBOM, pushes the gem to RubyGems.org through trusted publishing (no stored key)
(skipping a version already there), tags it and creates the GitHub release with the SBOM, its
`.sha256` and the JUnit report attached. Then, in each host app, `bundle update thecore_generators
--conservative` and commit `Gemfile.lock` together with the moved submodule pointer.

The nightly is watched by the Nightly watcher (thecore ADR 0018): a red nightly becomes a
"Nightly red" issue here.

Configured in the GitHub repository settings, not in files: **CodeQL** default setup (report-only),
**secret scanning with push protection** (a push containing a recognised secret is rejected: remove
it and rotate it, never bypass), **Dependabot alerts** with no `dependabot.yml`
(`docs/agents/security-scanning.md`).

## Agent skills

### Issue tracker

Tasks, issues, bugs, tickets and specs for this repository live **only** in its GitHub Issues
(`gabrieletassoni/thecore_generators`), handled with the `gh` CLI. See `docs/agents/issue-tracker.md`.

**Mandatory rule.** Whenever a skill or development work creates, reads, updates, comments on,
assigns, blocks or closes a task, issue, bug, ticket or spec (for example /to-tickets, /to-spec,
/triage, /wayfinder, /implement, /diagnosing-bugs, /code-review, closing a piece of work, a bug found
during a session), do it in this repository's GitHub Issues following `docs/agents/issue-tracker.md`.
Never use private tracker, `.scratch/` or local Markdown files as a tracker: private tracker is only for the repositories
on Bancolini's GitLab. `#123` means a GitHub issue number of this repository. If `gh` doesn't work,
stop and say so instead of falling back to another tracker.

### Triage labels

The five canonical triage roles map to GitHub labels with the same name (`needs-triage`,
`needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root, created lazily when the first
term or decision is resolved. See `docs/agents/domain.md`.

### Skills

Matt Pocock's skills come from the `mattpocock-skills` Claude Code plugin installed on the
developer's **host** (`claude plugins install mattpocock-skills`, official marketplace), never
vendored here: no `.agents/skills/`, `.claude/commands/` or `skills-lock.json`. Its `ask-matt` skill
maps how the skills connect.
