# Security scanning

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (CodeQL, secret scanning, Dependabot, brakeman.ignore). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

Configured in the GitHub repository settings, not in files:

- **CodeQL** default setup (Ruby, the Actions workflows, and JavaScript/TypeScript where the gem
  ships any): on every push to `release/3`, on pull requests and weekly. Findings: Security → Code
  scanning.
- **Secret scanning with push protection**: a push containing a recognised secret is rejected. It
  blocks the push itself. If it fires on a real secret, remove it from the commit and
  rotate the secret; never bypass it.
- **Dependabot alerts and security updates**, but no `dependabot.yml`, so no routine version-bump
  pull requests. This gem commits no `Gemfile.lock`, so Dependabot only sees the gemspec and the
  workflow Actions. CodeQL and Dependabot findings never block: GitHub notifies the owner. When one
  needs work, open a GitHub issue (see the Agent skills section of `CLAUDE.md`).

In files, run by the ATOM CI line's security job (since 3.24.0): **brakeman** blocks every push, PR,
release and nightly (EOL checks and obsolete ignores only at the nightly); **bundler-audit** on the
freshly resolved `Gemfile.lock` reports on a push and blocks a release and the nightly. Accepted
advisories go in `.bundler-audit.yml` (`- <id> # expires YYYY-MM-DD: <note>`; none today).
- `config/brakeman.ignore` (read by the line's brakeman, `--ensure-ignore-notes`) records false
  positives, each with a `note` saying why. It is empty since 3.22.1: the endpoint lookup uses
  `safe_constantize`, which Brakeman does not flag (see `docs/agents/custom-actions.md`).
