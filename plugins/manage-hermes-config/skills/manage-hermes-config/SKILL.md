---
name: manage-hermes-config
description: Use when changing what Hermes loads or how it runs.
---

# Manage Hermes config through Salt

`~/.hermes/config.yaml` is generated state, not a record. The record is
`~/salt-tooling`: declared in `etc/hermes-skills.json`, applied by
`bin/hermes-skills`, wired to the control node as `tooling.hermes_skills`. A
change made with `hermes config set` alone survives until the next apply and
then disappears, so declare the change first, then apply it.

## Scope: what Salt owns today

| Key | Declared in |
|---|---|
| `skills.external_dirs` | `etc/hermes-skills.json` → `external_dirs` |
| `skills.disabled` | `etc/hermes-skills.json` → `disabled` |

Everything else — `model`, `display`, toolsets, MCP servers, plugins,
credentials — is unmanaged. Salt never installs or upgrades Hermes; the 04:17
`update-agent-tooling.sh` cron on each host does that. Salt stays unprivileged,
because a state file runs arbitrary code even under `test=True`.

`tooling.hermes_skills` is wired to the control node only: the declared
external skill root is a local clone, so a fleet-wide apply would point other
hosts at a path that does not exist there.

## Change a skills key

1. Edit `~/salt-tooling/etc/hermes-skills.json` — not the live config.
2. `bin/hermes-skills --show` diffs live against declared and marks drift.
3. `bin/salt-local state.apply tooling.hermes_skills test=True`, then without
   `test=True`.
4. Finish only when `bin/hermes-skills --check` exits 0 **and** a second dry run
   reports no changes. A state that keeps reporting a change has an `unless`
   check that is wrong, not a change that failed.
5. Commit and push `~/salt-tooling`.

## Enable or disable a skill

Edit the `disabled` list: enabling means removing the name from it, since there
is no separate enable list. Keep the list sorted so diffs stay reviewable, and
check the resulting count with `hermes skills list` (its last line reports
enabled/disabled totals). A name matching no installed skill is harmless but
dead weight, which is how the list silently rots.

A manual `hermes config set skills.disabled '…'` is legitimate for a quick
experiment; it loses to the next apply by design. Declare it in the JSON when it
should survive.

## Enable or disable a toolset for a platform

Toolset selection is a saved per-platform allowlist: `platform_toolsets.<platform>`
in config.yaml. A saved list is authoritative — only the listed toolsets resolve,
and an unlisted toolset is never loaded even when its backend is healthy. When the
key is absent, the platform falls back to its default bundle — read the per-platform
name from `PlatformInfo.default_toolset` in `hermes_cli/platforms.py`: cli →
`hermes-cli`, api_server → `hermes-api-server` (Hermes' general agent tools:
terminal, files, browser, web, …, no clarify), messaging platforms →
`hermes-<platform>`. Platforms are independent: enabling a toolset for cli does
nothing for an api_server session, and the API server ignores tool schemas a
client sends in the request body, so a client app's own tools never become
callable through it. There is no on-demand loading: deferred tool
search only offers tools already enabled in the session, and enabled MCP servers
merge in independently of the list (so an MCP tool can be visible while a core
toolset is off).

`hermes tools enable <toolset> --platform cli` works non-interactively; the bare
`hermes tools` picker and `hermes tools --summary` need a TTY, while `hermes tools
list` prints enabled/disabled state piped. Read the result back with
`hermes config get platform_toolsets.cli`: the enable command rewrites the saved
list from the effective set, so plugin toolsets that were only implicitly enabled
can be added alongside the one you asked for. Remove the strays with
`hermes config set platform_toolsets.cli '["file","skills","terminal","vision","web"]'`
(a JSON list works as the value). Toolset changes take effect at the next session
start, not mid-session.

Before enabling anything, confirm the toolset actually provides the capability
asked for (check `TOOLSETS` in `tools/toolsets.py` or the plugin's `provides_tools`
in its `plugin.yaml`). Enabling `mobile_device`, for example, adds phone calendar,
contacts, location and alarm tools — no screen control — so it does nothing for a
request about a separate on-device phone agent. If an experiment was the wrong
move, write the list you read before the change back with `hermes config set` and
verify with `hermes config get platform_toolsets.cli`.

`hermes plugins enable <plugin>` also edits config: it adds the plugin's toolset
to EVERY saved `platform_toolsets` list (cli, telegram, discord, whatsapp, slack,
signal, …) through `hermes_cli/plugins_cmd.py::_toggle_plugin_toolset`. That is
right for ordinary toolsets but wrong for a session-gated toolset a client
executes only when attached (e.g. `ares_phone`'s `phone`, folded in per session by
core): listing it offers it to every surface, and it even appears in the running
session's tool list. After enabling such a plugin, strip its toolset back out with
`python -c "from hermes_cli.plugins_cmd import _toggle_plugin_toolset; _toggle_plugin_toolset('<plugin>', enable=False, toolset_key='<toolset>')"`
(goes through `save_config`), then confirm no saved layer contains it with
`hermes config get` / `load_config()` — never hand-edit the YAML. `hermes plugins
disable` would remove it the same way but also turns the plugin off.

To judge which disabled toolsets would actually work, run `hermes doctor` and read
the Tool Availability block (✓ = usable, ⚠ = missing dependency/key). A ✓ backend
is not sufficient on its own: some tools have separate config switches, e.g. the
`memory` toolset produces nothing unless `memory.memory_enabled` or
`memory.user_profile_enabled` is true.

## Let a client's own tools reach the model

When an OpenAI-compatible client ships its own `tools` array (a phone agent's
screen tools, a custom toolset) and needs the model to emit `tool_calls` for
the client to execute, the Hermes API server (`api_server`, `:8642`) is the
wrong endpoint — it ignores client tools, runs Hermes' own agent loop, and
replies in plain text. Traffic through Hermes' gateway conversations is
registered as Hermes sessions; a pass-through path is stateless and never
shows up in Hermes history.

Check for an existing OpenAI-compatible gateway on the host BEFORE building
anything. Robbie already runs LiteLLM (`llm-stack` container on `:4000`,
`https://litellm.dogpaw.online/v1`, `-mesh` alias) which forwards request
bodies untouched — client `tools`, streaming and `tool_calls` all pass — and
already carries the DeepSeek key. Point the client there:

- provider "Other" / base URL `https://litellm.dogpaw.online/v1/`
  (`https://litellm-mesh.dogpaw.online/v1/` on Nord Meshnet)
- API key = `LITELLM_MASTER_KEY` from `~/paperless-stack/.env` (LiteLLM runs
  without a DB, so no per-client virtual keys exist — the client carries the
  master key; tell the user)
- model `deepseek-flash` (or `deepseek-v4-pro`); `/v1/models` lists them.

Verify with the tool probe before declaring it done: POST
`/v1/chat/completions` with a fake tool (e.g. `open_app`), assert
`finish_reason: tool_calls` plus the function name/arguments, for both
`stream: false` and `stream: true`; a request with no key → 401. Confirm it
creates no Hermes session by comparing `select count(*) from sessions` in
`~/.hermes/state.db` before and after.

Only when no gateway exists is `hermes proxy` the in-Hermes fallback: a raw
`/v1` forwarder that attaches the upstream credential and rewrites nothing.
Built-in adapters are OAuth-only (`nous`, `xai`); an API-key provider needs a
small registry adapter (`hermes_cli/proxy/adapters/provider_key.py` using
`hermes_cli.auth.resolve_api_key_provider_credentials(provider_id)`, plus a
fallback in `adapters/__init__.py:get_adapter`), a user systemd unit
(`hermes proxy start --provider <name> --host 0.0.0.0 --port 8645`, token in
`~/.hermes/proxy_token`, `/health` needs it too), and — since plain HTTP puts
the bearer on the LAN — an HTTPS vhost via `lan-service-subdomains`. A
systemd unit alone is not a finished rollout: check `etc/fleet.json`
expectations and the system docs too.

Operator preference: when a request needs new persistent infrastructure
(another proxy, systemd unit, vhost, DNS name), present options with
trade-offs and get sign-off first — the user says "let's discuss first".
Prefer reusing what is already running over standing up a parallel service,
and when retiring a temporary stack remove every piece (patch, unit, token
file, vhost, DNS record, fleet.json expectation, docs) and verify each.

`~/.hermes/hermes-agent` is a git checkout that `hermes update` resets: record
local patches (files touched, purpose, revert, re-apply note) in
`~/system-docs/hermes.md` under Quirks so the next session can restore them.

## Add a skill that must survive

Only one of the two homes is durable:

- **Durable (Art-authored):**
  `~/opt/personal-skill-marketplace/plugins/<name>/skills/<name>/SKILL.md`,
  registered in `.claude-plugin/marketplace.json` and, for Codex,
  `.codex-plugin/plugin.json`. `install-skills.sh` symlinks it into
  `~/.claude/skills`, `~/.codex/skills`, `~/.hermes/skills/artrichards/` and
  each Hermes profile's `artrichards/`; `bin/salt-local state.apply tooling.skills`
  pulls and relinks on every host.
- **Host-local:** a skill created with `skill_manage` lands in
  `~/.hermes/skills/<category>/`. Nothing syncs or links it, and it dies with
  the host. Port it into the marketplace once it earns its place.

A new marketplace skill needs no Salt edit — `tooling.skills` links whatever the
clone holds. Just keep its name out of `etc/hermes-skills.json` → `disabled`.

## Extend the mechanism to another key

Add the key to `KEYS` in `~/salt-tooling/bin/hermes-skills` and to
`etc/hermes-skills.json`; the state needs no change because it calls the script.
Keep the script's one rule: read with `hermes config get <key> --json`, compare
as sets, write with `hermes config set <key> <json>`. Never hand-edit
`~/.hermes/config.yaml` and never `file.manage` it — Hermes owns that file's
format and validation, and a stray indent breaks the running gateway.

## Diagnose a disagreement between Hermes and Salt

- `bin/hermes-skills --show` — field-level diff, writes nothing.
- `hermes config get skills.disabled --json` — what Hermes actually read.
- `hermes skills list` — the resulting counts.
- `bin/salt-local state.apply tooling.hermes_skills test=True` — what Salt would change.

`hermes config get/set skills.disabled` prints "not a recognized config key" on
stderr. `skills.disabled` is not in Hermes' config schema, but the loader reads
it; the note is cosmetic and not a failure.

Restore the declared state at any time with `bin/hermes-skills` (no flags) — it
needs no Salt and is the fastest way back after an experiment.

`skills.*` is read when a session starts: restart the agent or open a new
session before claiming the new skill set is live in the current conversation.
