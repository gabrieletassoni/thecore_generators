# Behaviour inventory: thecore_generators

- **ATOM**: thecore_generators, release line 3 (3.20.0)
- **Last full audit**: none
- **Seams**: Model and migration hook (not drafted) · Association wiring (not drafted) · Action generators (not drafted) · ATOM generator (not drafted) · check_practices (not drafted) · App template (not drafted)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `GEN-`).
Inventory, tests and code change in the same commit.

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (thecore_generators#31, 2026-12-06) per thecore ADR 0014.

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
