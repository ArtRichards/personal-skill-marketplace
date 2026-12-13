# ArtRichards Personal Skill Marketplace

A Claude Code plugin marketplace for personal host-maintenance and workflow
skills. Each skill ships as its own plugin so they can be installed
independently.

## Plugins

### update-system-status

Keeps a host's `~/system-docs/` directory accurate. The skill owns:

- `system-status.md` — a living, dated record of host facts (storage, disks,
  services, hardware, quirks), edited minimally and deduplicated on every pass;
- plan/spec lifecycle — system plans, specs, and runbooks live in
  `~/system-docs/` only, and completed plans move to
  `~/system-docs/archive/YYYY-MM-DD/` with all references updated;
- `INDEX.md` — a one-line-per-doc map of everything active and archived, kept
  in lockstep with the directory contents.

It is designed to trigger proactively at the end of any agent turn that touched
system state (services, ZFS pools, disks, hardware, sudo grants, samba,
networking, kernel/driver, persistent system-level configs), surfaced a new
system fact, or authored/completed a system plan.

To adopt it on a host, create `~/system-docs/` with a `system-status.md` and
point your `CLAUDE.md` at it (see the skill's SKILL.md for the conventions the
skill enforces).

### product-feedback-workflow

Turns product-feedback videos, transcripts, or meeting notes into one
evidence-backed Markdown report with prioritized findings, exact UI
locations, and verification steps. The skill bootstraps or updates the public
tool repo [`ArtRichards/product-feedback-workflow`](https://github.com/ArtRichards/product-feedback-workflow)
at `~/opt/product-feedback-workflow`, loads the operator's private env file,
and follows that repo's `WORKFLOW.md`. It does not embed credentials or
client session data.

### create-deb

Packages any script, application, or service as a Debian (`.deb`) package for
system-wide installation. Invoke with `/create-deb [source-path]`. Ships
reference docs (control files, maintainer scripts, common pitfalls) and
templates for `control`, `postinst`, and `postrm`. Moved here from the former
standalone [create-deb-skill](https://github.com/ArtRichards/create-deb-skill)
repository.

### manage-hermes-config

Makes Hermes' own configuration reproducible. The declared state lives in the
Salt repo (`~/salt-tooling/etc/hermes-skills.json`), is applied by
`bin/hermes-skills` and the `tooling.hermes_skills` state, and can be restored
at any time — so a change to which skills Hermes loads is a committed
declaration, not a live edit that the next apply reverts. It also draws the line
between a durable skill (this marketplace, symlinked into Hermes) and a
host-local one created by the agent.

### pi-setup

Operating runbook for [ArtRichards/pi-setup](https://github.com/ArtRichards/pi-setup),
the public Pi coding-agent configuration: the general-purpose `subagent`
extension (optional named agents, recursion guard), `settings.json`, and the
DeepSeek model catalog. Covers install/update with `install.sh`, editing and
smoke-testing the extension, Pi's resource discovery paths
(`~/.pi/agent/{skills,extensions,prompts}`), and secret-safe pushes for the
public repo. Use it when setting up Pi on a host or changing `~/.pi/agent`
config.

## Install

### On my own hosts (the convention for every ArtRichards-authored skill)

One clone per host, skills symlinked from it, updated with `git pull`:

```bash
git clone git@github.com:ArtRichards/personal-skill-marketplace.git ~/opt/personal-skill-marketplace
~/opt/personal-skill-marketplace/install-skills.sh
```

**To update everything at once** (this clone, the `agent-playbook-suite` plugin for
Claude Code and Codex, the `product-feedback-workflow` tool clone when present,
and `docs-cli`):

```bash
~/opt/personal-skill-marketplace/update-skills.sh
```

Telling Claude or Codex "update my ArtRichards skills" means: run that script, then
restart the agent so the skill index reloads.

**To update every agent tool on the host**, not only the skills (`update-skills.sh`
plus Pi itself and its extensions, Hermes and its hub skills and plugins, and the
Claude Code and Codex CLIs):

```bash
~/opt/personal-skill-marketplace/update-agent-tooling.sh
```

Cron runs it daily at 04:17 on every host (`17 4 * * *`, log
`~/.local/state/agent-tooling/update.log`), so a published version reaches every
machine within a day with nobody asking. `--dry-run` prints the steps without
changing anything; `--no-clis` skips the two app upgrades; `--no-hermes` skips the
Hermes self-update (safe while a Hermes session is open). It exits non-zero when a
step failed, and the other steps still run.

**The `agent-playbook-suite` plugin is converged by Salt, not by this repo.**
The control node (`~/salt-tooling`) reads the published version once and the
`tooling.playbook` state brings every host to it, on a systemd timer that Salt
owns. Nothing here needs to run for that; the 04:17 pass stays the fallback.

`install-skills.sh` is idempotent. It symlinks every `plugins/<plugin>/skills/<skill>/`
into `~/.claude/skills/<skill>` (and `~/.codex/skills/<skill>` when that directory
exists, plus `~/.pi/agent/skills/<skill>` when `~/.pi/agent` exists), re-points stale
links, and refuses to clobber a real directory. Re-run it after adding a plugin.
To pick up changes on a host:

```bash
git -C ~/opt/personal-skill-marketplace pull --ff-only
```

Do **not** also `claude plugin install` these plugins on such a host — the skills
would be listed twice. Edit skills in the clone, commit, push, then pull on the other
hosts. Hosts set up this way: `ivory`, `monitor`, `robbie`, `voyager`.

Skills authored by Art that live in **other** repos keep their own install path and are
not duplicated here: the agent-playbook-suite skills (`create-milestones`,
`project-foundation`, `ship-milestone`, `simplify`, `sync-and-commit`, `docs`, …) come
from the `ArtRichards/agent-playbook-suite` plugin via `claude plugin install`, and the
`docs` skill also ships inside the `docs-cli` package. The
`product-feedback-workflow` plugin bootstraps its own public tool repo instead of
vendoring it here, so updates come from `ArtRichards/product-feedback-workflow`.

### Anywhere else (marketplace install)

For Claude Code:

```bash
claude plugin marketplace add ArtRichards/personal-skill-marketplace
claude plugin install update-system-status@personal-skill-marketplace
claude plugin install create-deb@personal-skill-marketplace
claude plugin install product-feedback-workflow@personal-skill-marketplace
claude plugin install manage-hermes-config@personal-skill-marketplace
claude plugin install pi-setup@personal-skill-marketplace
```

For Codex:

```bash
codex plugin marketplace add ArtRichards/personal-skill-marketplace --ref main
codex plugin add update-system-status@personal-skill-marketplace
codex plugin add create-deb@personal-skill-marketplace
codex plugin add product-feedback-workflow@personal-skill-marketplace
codex plugin add manage-hermes-config@personal-skill-marketplace
codex plugin add pi-setup@personal-skill-marketplace
```

## Retired plugins

- `next-task` (0.1.0, 2026-10-03) — deprecated the same day it was added; no longer
  used. History remains at tag `next-task-v0.1.0`. `install-skills.sh` prunes its
  symlinks on the next run.

## Layout

- `.claude-plugin/marketplace.json` — Claude Code marketplace manifest
- `.agents/plugins/marketplace.json` — Codex marketplace manifest
- `update-skills.sh` — one-shot updater for every ArtRichards skill source on a host
- `update-agent-tooling.sh` — that, plus Pi, Hermes and the Claude Code/Codex CLIs; what cron runs
- `install-skills.sh` — symlinks all skills into `~/.claude/skills` / `~/.codex/skills` / `~/.pi/agent/skills`
- `scripts/validate-manifests.py` — the manifest/payload check CI and the pre-commit hook run
- `scripts/bump-version.sh` — bump one plugin's version in all three manifests
- `.githooks/pre-commit` — runs the validator before each commit (needs `core.hooksPath .githooks`)
- `plugins/<plugin>/` — one directory per plugin, each with its own
  `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json`, and `skills/`
  payload

## Releasing

The version of a plugin is declared in three places, and CI fails the push if
they disagree — that is how `update-system-status` sat at 0.1.4 in the
marketplace and 0.1.5 in `plugin.json`, red on every push to `main` for ten
days. Never edit those versions by hand:

1. Edit the skill payload under `plugins/<plugin>/skills/`.
2. Bump the version everywhere with one command:
   `scripts/bump-version.sh <plugin> <x.y.z>`
   (it rewrites `plugins/<plugin>/.claude-plugin/plugin.json`,
   `plugins/<plugin>/.codex-plugin/plugin.json`, and the matching
   `.claude-plugin/marketplace.json` entry, then runs the validator).
3. Commit to `main` and add an annotated per-plugin tag
   `<plugin>-vX.Y.Z` matching the manifest version (e.g.
   `create-deb-v0.1.0`). The marketplace installs from `main`; tags are
   release markers for history and rollback. (The repo-wide `v0.1.0` tag
   predates the second plugin.)
4. Push, then run `~/opt/personal-skill-marketplace/update-skills.sh` on every
   host listed under Install.

Adding or removing a plugin also means editing both marketplace manifests
(`.claude-plugin/marketplace.json` and `.agents/plugins/marketplace.json`).
`scripts/validate-manifests.py` is the single definition of "valid": CI runs
it, and `.githooks/pre-commit` runs it before each local commit
(`git config core.hooksPath .githooks`, which `install-skills.sh` sets).

## License

MIT
