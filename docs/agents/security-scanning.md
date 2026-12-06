# Security scanning

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (CodeQL, secret scanning, Dependabot). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

In CI, the ATOM CI line `atom-ci/v3` (thin caller `.github/workflows/gempush.yml`, thecore
ADR 0011) runs the security job: bundler-audit on a freshly resolved `Gemfile.lock` (reports at
push, blocks at release and nightly; accepted findings in `.bundler-audit.yml`, each
`- <id> # expires YYYY-MM-DD: <note>`, none today) and brakeman only where `app/` exists (this gem
has none, so it is skipped). The licence gate on the gem SBOM blocks at every moment
(`licence-gate: blocking`).

Configured in the GitHub repository settings, not in files:

- **CodeQL** default setup (Ruby, the Actions workflows, and JavaScript/TypeScript where the gem
  ships any): on every push to `release/3`, on pull requests and weekly. Findings: Security → Code
  scanning. Report-only.
- **Secret scanning with push protection**: a push containing a recognised secret is rejected. If
  it fires on a real secret, remove it from the commit and rotate the secret; never bypass it.
- **Dependabot alerts and security updates**, but no `dependabot.yml`, so no routine version-bump
  pull requests. This gem commits no `Gemfile.lock`, so Dependabot only sees the gemspec and the
  workflow Actions; the line's bundler-audit covers the resolved Ruby dependencies.
- CodeQL and Dependabot findings never block a release: GitHub notifies the owner. When one needs
  work, open a GitHub issue (see Agent skills in `CLAUDE.md`).
