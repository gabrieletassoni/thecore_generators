# App application template

`lib/templates/app_template.rb`, applied by `rails new -m` (ADR 0005 in thecore, thecore_generators
#17/#23/#27/#29/#47/#57). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it
describes changes. Behaviour inventory: GEN-062..GEN-071, GEN-076..GEN-078.

## What it is

A genuine **Rails application template**, not a `Thor::Group` generator: `rails new -m <path>`
evaluates it with `self` bound to the `Rails::Generators::AppGenerator`, so it has the template DSL
(`gem`, `gsub_file`, `create_file`, `yes?`, `ask`, `after_bundle`, `generate`, `rails_command`,
`bundle_command`, and the generator's own `build(:gitignore)`).

Since 3.24.0 (#57, thecore_devcontainer#76, spec 3 of the Thecore Workspace) it writes **content
only** and **fetches nothing**: everything it writes ships in this gem, so a gem version always writes
the same app. The Thecore Workspace owns what the template no longer writes: the devcontainer,
`vendor/submodules`/`vendor/external` (ATOMs live in the Workspace's `atoms/`), the repository and
its branch, the forge project, the database. Run it from the installed gem, never from a URL of a
moving branch:

```bash
THECORE_APP_TEMPLATE_NON_INTERACTIVE=1 THECORE_APP_TEMPLATE_RUN_INSTALLERS=true \
THECORE_APP_TEMPLATE_FORGE=github THECORE_APP_TEMPLATE_LICENCE=MIT \
  rails _8.1.4.1_ new apps/my-app --database=postgresql --skip-git \
  -m "$(dirname "$(gem which thecore_generators)")/templates/app_template.rb"
```

That is what `thecore-workspace add-app --new` runs (from the gem version the dev image pins), then
it makes the repository on `release/3`, commits, creates the forge project and links the app. With
`--skip-git` the template still writes Rails' `.gitignore`.

The template `require`s `lib/generators/thecore/app_template_settings.rb` (its switches),
`repo_files.rb` (the files a new repo gets) and `line_rubocop.rb` (its lint files and autocorrect) by path from its own location: a Rails template runs
before the app's bundle, so it can only reach this gem's code through the file it was loaded from.
Rails swallows a template's `LoadError` and goes on, so a broken require shows up only as missing
files: the template tests catch it.

## Switches (`Thecore::Generators::AppTemplateSettings`, GEN-069)

Read from the environment before anything is written; a wrong value aborts (exit 1) with the
skeleton as Rails wrote it.

| Variable | Values | Unset |
| --- | --- | --- |
| `THECORE_APP_TEMPLATE_NON_INTERACTIVE` | any non-blank value | interactive |
| `THECORE_APP_TEMPLATE_RUN_INSTALLERS` | `true` / `false`, any case | required non-interactively, else `yes?` |
| `THECORE_APP_TEMPLATE_FORGE` | `github` / `gitlab`, any case | required non-interactively, else `ask` (after the installers question) |
| `THECORE_APP_TEMPLATE_LICENCE` | an SPDX id or expression (`MIT`), or `proprietary` (`LicenseRef-Bancolini-Proprietary`, as `thecore:atom` with a private `--gem-host`; no licence file) | required non-interactively, else `ask` (after the forge); never a silent MIT |

Non-interactive mode is explicit only, never guessed from a missing TTY: `rails new` gives the
template a pipe for stdin also when a person answers.

## What it writes

- **Gemfile** (GEN-062): `devise`, `cancancan`, `rails_admin`, `sassc-rails`; the ATOMs pinned
  `"~> MAJOR.MINOR"` only, the one form the ATOM CI line's pins job accepts (thecore#54):
  `model_driven_api ~> 3.14`, `thecore_ui_rails_admin ~> 3.9`, `thecore_backend_commons ~> 3.16`,
  `thecore_background_jobs ~> 3.3`, `thecore_auth_commons ~> 3.7` (each minor at or above the release
  with a fix new apps need; the reasons are in the template); `rails ~> 8.1.4, >= 8.1.4.1` and
  `puma >= 7.2.1` rewritten in place; `image_processing ~> 2.3` plus `ruby-vips` (`require: false`);
  `rails-erd` and `thecore_generators ~> <this gem's major.minor>` in `:development`; `rubocop` and
  `rubocop-rails` at the line's `ci/versions.yml` versions (`RepoFiles::RUBOCOP_VERSION`,
  `RUBOCOP_RAILS_VERSION`) instead of `rubocop-rails-omakase`; the optional ATOMs commented out;
  Propshaft swapped for `sprockets-rails` with its manifest and layout fix.
- **Thecore 3 runtime** (GEN-063, GEN-064, GEN-071): no Dockerfile, Kamal, Thruster, Solid Cache or
  Rails' multi-database Solid files; Solid Cable's `config/cable.yml`; the Devise ORM hook, the empty
  `Ability`, the ApplicationCable base classes; no `workers` in `config/puma.rb`.
- **The files of a new repo** (GEN-065, GEN-066, GEN-077, GEN-078; `Thecore::Generators::RepoFiles`,
  shared with `thecore:atom`, contents in `lib/generators/thecore/repo_files/`):
  - `config/database.yml`: the Workspace's standard one (below);
  - `CLAUDE.md`: the slim one, what the app is, its commands, its peculiarities; the working rules are
    the Workspace's;
  - the CI of the chosen forge, every job of the ATOM CI line, all blocking: on GitHub
    `.github/workflows/ci.yml` (the line's `host-test.yml` reusable workflow for the tests, the
    line's `ci/bin/*` scripts, checked out at `atom-ci/v3`, for lint, security, practices, pins,
    SBOM, licence gate, and the nightly Security reports); on GitLab `.gitlab-ci.yml` (the line's
    `ci/versions.yml`, `ci/gitlab/host-test.yml`, `ci/gitlab/host-security.yml` includes, plus lint,
    SBOM and licence gate jobs on the line's scripts). The SBOM names the app after its folder and
    declares its licence;
  - `.coverage-floor.yml` (line 100, branch 100, `RepoFiles::COVERAGE_FLOORS`: what a new app measures in CI,
    eager-loaded, with its health check test, `test/integration/health_check_test.rb`), `.rubocop.yml` (the line's base, plus
    Devise's initializer excluded from `Layout/LineLength`) and `.rubocop`, `version` (`0.1.0`), and
    `MIT-LICENSE` when the licence is MIT;
  - `.gitignore`: Rails' own (also with `--skip-git`), `/config/master.key` always, then
    `RepoFiles.gitignore_block`: `/Gemfile.workspace` and `/Gemfile.workspace.lock` (the alternative
    Gemfile pair `thecore-workspace link` writes) and the line's local files, then `/erd.*`, the diagram the
    rake task `erd:install` adds writes at every `db:migrate` in development.
  Rails' own CI (`.github/workflows/ci.yml`, `.github/dependabot.yml`, `bin/ci`, `config/ci.rb`) is
  removed: one CI, the line's.
- **After the bundle**: the installer chain when chosen (GEN-070: `bundle install`, `devise:install
  --orm=active_record`, `rails_admin:install app --asset=sprockets` and the removal of the `sassc-rails`
  line it repeats (`RepoFiles.without_repeated_gems`, GEN-080), `active_storage:install`,
  `action_text:install`, `bundle install`, `action_mailbox:install`, `erd:install`,
  `thecore_backend_commons:install`, `thecore_background_jobs:install`), then `bundle lock
  --add-checksums` (the line's SBOM job reads every gem's sha256 from the lock) and `rubocop -A` on this gem's
  copy of the line's base (`LineRubocop.autocorrect`: no download), so the first pipeline's lint job is green. With `--skip-bundle` and no installers, none of it runs.

A freshly generated app, installers on, passes every job of the line on its first pipeline, also at
the release moment (bundler-audit blocking): checked by hand against the line's scripts before 3.24.0.

## The standard database.yml (GEN-078)

PostgreSQL only. Development and test are `<base>_dev` and `<base>_test`, where `<base>` is the
folder directly under the Workspace's `apps/`, `atoms/` or `worktrees/` holding the Rails root, else
the git work tree's root folder (CI, a lone clone), else the Rails root's own folder, with `-` turned
into `_`. The server, user and password come from libpq's `PG*` variables; production takes only
`DATABASE_URL`, and `DATABASE_URL`, when set, wins everywhere (Rails merges it). An ATOM's Dummy app
gets the same file, so an ATOM's databases are named after the ATOM.

## Tests

`test/templates/app_template_test.rb` runs `rails new -m` as a subprocess, `--skip-bundle
--skip-git`, with `test/support/offline.rb` preloaded (every TCP connection of it and its children
fails and is logged; the log must be empty): both forges, the offline autocorrect, every required and forbidden file, the Gemfile pins and floors, the switches'
aborts, the interactive forge and licence questions, the asset pipeline warning. `app_template_settings_test.rb`
covers the switches. The opt-in S3 (`THECORE_REAL_INSTALL=1`) bundles for real, runs the installer
chain, migrates, runs the app's tests, generates the three actions and requests them as an admin and as a plain
user (GEN-081), and boots production on Solid Queue and Solid Cable.
