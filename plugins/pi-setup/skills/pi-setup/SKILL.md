---
name: pi-setup
description: Install, update, or extend Art's Pi coding-agent setup (public repo ArtRichards/pi-setup) — the general-purpose `subagent` extension, settings/model catalog, secret-safe installs, and syncing changes back to the repo. Use when setting up Pi on a host, changing ~/.pi/agent config, working on the subagent tool, or answering how to use subagents or refresh the Pi setup.
---

# Pi Setup

Canonical documentation for this setup lives in
`~/system-docs/pi-setup.md` (private host docs, per-host branch). This skill is
the operational runbook; the public artifacts live in
`https://github.com/ArtRichards/pi-setup`.

## What the setup is

| Path (in the public repo) | Installs to | Purpose |
|---|---|---|
| `extensions/subagent/` | `~/.pi/agent/extensions/subagent/` | `subagent` tool: isolated-context child `pi` processes, plus `cli:` transports that run Claude Code / Codex directly |
| `agents/` | `~/.pi/agent/agents/` | Agent definitions: `codex` (`cli: codex`, yolo) and `claude` (`cli: claude`) |
| `settings.json` | `~/.pi/agent/settings.json` | default provider/model/thinking, `enabledModels` |
| `models.json` | `~/.pi/agent/models.json` | custom provider catalog (DeepSeek on robbie) |
| `install.sh` | — | copies the above, moving replaced files to `$PI_AGENT_DIR/.backups/` |

The checkout on robbie is `~/pi-setup`. Treat the repo as source of truth; the
`~/.pi/agent/` copies are installed artifacts (copies, not symlinks, so Pi
upgrades never break them).

**Never committed:** `auth.json` (API keys), `sessions/` (chat history),
`models-store.json`, `bin/`, `install/`. `.gitignore` enforces this; keep it that
way.

## Install or update on a host

```bash
# first time
git clone git@github.com:ArtRichards/pi-setup.git ~/pi-setup

# every update
git -C ~/pi-setup pull --ff-only
~/pi-setup/install.sh

# authenticate separately — the repo has no keys
pi auth login deepseek          # or the provider you use
```

`install.sh` writes to `${PI_AGENT_DIR:-$HOME/.pi/agent}` and moves any existing
`settings.json`, `models.json`, or `extensions/subagent/` to
`*.bak-YYYYMMDD-HHMMSS` first. It is idempotent; re-running is safe.

After installing, run `/reload` inside an active Pi session or restart Pi.
On hosts that do not use DeepSeek, skip `models.json` and adjust
`defaultProvider` / `defaultModel` / `enabledModels` in `settings.json`.

## Changing the subagent tool

1. Edit the checkout: `~/pi-setup/extensions/subagent/{index.ts,agents.ts}`.
2. Syntax-check: `node --experimental-strip-types --check ~/pi-setup/extensions/subagent/index.ts`
   (and `agents.ts`).
3. Install: `~/pi-setup/install.sh`, then `/reload` / restart Pi.
4. Smoke-test end to end (cheap model, one tool call):

   ```bash
   pi -p --no-session --model deepseek/deepseek-flash --thinking off \
     "Call the subagent tool exactly once with no agent field, task: 'Reply with the single word PONG and nothing else.' Then report its output."
   ```

5. Commit and push the repo. Other hosts pick it up with
   `git pull --ff-only && ./install.sh`.

Do not edit `~/.pi/agent/extensions/subagent/` and call it done — that copy will
be overwritten by the next install and is invisible to other hosts.

## How the subagent tool is meant to be used

General-purpose is the default: omit `agent`, and the child inherits the
caller's model and thinking level, runs Pi's normal system prompt, and gets the
default tool set.

```jsonc
{ "task": "Find every TODO in src/ and summarize by file." }        // single
{ "tasks": [ { "task": "..." }, { "task": "..." } ] }               // parallel
{ "chain": [ { "task": "..." }, { "task": "... {previous}" } ] }    // sequential
```

- `{previous}` is replaced with the prior chain step's final output.
- Children get `--exclude-tools subagent`, so they cannot recurse.
- Limits: 8 parallel tasks, 4 concurrent, 50 KB per result.
- Named agents are optional: `~/.pi/agent/agents/*.md` (user scope) or
  `<project>/.pi/agents/*.md` (needs `agentScope: "both"`; project agents are
  repo-controlled and confirm-first). Frontmatter needs `name` + `description`;
  optional `tools`, `model`. An agent file named `general.md` overrides the
  built-in general-purpose agent.
- There are deliberately **no canned agents or prompt templates** in this setup.
  Do not re-add the example `scout/planner/reviewer/worker` roles or
  `/implement`-style workflows unless the operator asks. The two shipped agents
  (`codex`, `claude`) are transports, not roles.

### Agents backed by the Claude Code / Codex CLI

An agent file with `cli:` runs that CLI as the subagent instead of a child
`pi` process. Use this when the operator wants the subagent to *be* Claude or
Codex — the CLI's own login, model, system prompt, tools, hooks, and sandbox —
rather than a DeepSeek Pi process shelling out to it.

```markdown
---
name: codex
description: Codex CLI as a full coding agent
cli: codex          # -> codex exec --json --skip-git-repo-check --dangerously-bypass-approvals-and-sandbox -C <cwd>
---
```

- `cli: codex` is **yolo**: no approval prompts, no sandbox. Deliberate — a
  single-shot delegated worker has nobody to answer an approval prompt. Override
  with `cliArgs: ["--sandbox", "workspace-write"]` to restore one.
- `cli: claude` -> `claude -p <task> --output-format stream-json --verbose`;
  Claude Code keeps its own permission config (`--permission-mode
  bypassPermissions` via `cliArgs` for yolo).
- `model:` is forwarded to the CLI; omit it to use the CLI's configured model.
  Never pin it to a Pi provider model id.
- Do **not** solve this by logging Pi in to Anthropic/OpenAI or by copying CLI
  OAuth tokens into `auth.json`. The operator explicitly rejected that; the CLIs
  own their credentials.
- Transport code lives in `extensions/subagent/clis.ts`; spawn/parse in
  `runCliAgent` in `index.ts`.

## Deploying to another host

```bash
# Pi, non-interactively: the installer needs a TTY and asks y/n
curl -fsSL https://pi.dev/install.sh -o /tmp/pi-install.sh
printf 'y\nn\nn\n' > /tmp/ans.txt
script -qec "sh /tmp/pi-install.sh" /dev/null < /tmp/ans.txt

git clone https://github.com/ArtRichards/pi-setup.git ~/pi-setup   # https: some hosts lack GH ssh
~/pi-setup/install.sh
# then merge credentials into ~/.pi/agent/auth.json (never in the repo), chmod 600
```

Traps learned on ivory/slice/voyager (2026-12-04):

- **Redirect `</dev/null` on every `pi -p` run over ssh.** Print mode treats
  piped stdin as extra prompt text, so a heredoc-delivered command makes the
  agent answer your script instead of running the tool call.
- **No TTY → the installer aborts** with "No terminal detected"; `script -qec`
  fixes it. Answer `n` to the final "Start pi now?" or kill the TUI it spawns.
- **No bundled `pi-node`** (nvm-based hosts like voyager): `pi` needs node on
  PATH — install nvm LTS and keep `nvm alias default lts/*` in `.bashrc`.
- Missing CLI = clear ENOENT failure at spawn, not a hang (voyager has `claude`
  but no `codex`).

## Secret hygiene before any push

The repo is public. Before pushing, scan the tree for the live key and generic
token patterns (prints filenames only, never the secret):

```bash
cd ~/pi-setup && node -e '
const fs=require("fs"),path=require("path");
const key=require(process.env.HOME+"/.pi/agent/auth.json").deepseek.key;
const walk=d=>fs.readdirSync(d,{withFileTypes:true}).flatMap(e=>{const p=path.join(d,e.name);if(e.name===".git")return[];return e.isDirectory()?walk(p):[p]});
let bad=0;
for(const f of walk(".")){const t=fs.readFileSync(f,"utf8");if(t.includes(key)||/gho_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9]{20,}/.test(t)){console.log("LEAK:",f);bad++}}
console.log(bad?"FAILED":"clean");
'
```

If `auth.json` is ever staged, stop, `git reset`, rotate the key, and remove it
from history before pushing.

## Pi-specific gotchas

- **User skills directory is `~/.pi/agent/skills/`.** Pi does *not* read
  `~/.claude/skills/`. The marketplace's `install-skills.sh` links into
  `~/.claude/skills`, `~/.codex/skills`, and (when `~/.pi/agent` exists)
  `~/.pi/agent/skills`, so this skill and the other ArtRichards skills load in
  Pi. After changing marketplace skills, re-run `install-skills.sh` and restart
  Pi.
- Prompt templates load from `~/.pi/agent/prompts/*.md`; extensions from
  `~/.pi/agent/extensions/`; both are discovered automatically, no settings
  entry required.
- The child process is `pi --mode json -p --no-session`, so it has no session
  file and its usage is not added to the parent session's totals.
- `PI_AGENT_DIR` overrides the config directory (used by tests and
  `install.sh`).
