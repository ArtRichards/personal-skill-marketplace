#!/usr/bin/env bash
# Update every agent tool on this host, in one pass:
#   1. ArtRichards skills + plugin marketplaces + docs-cli   (update-skills.sh)
#   2. Pi itself, its extensions and model catalogs          (pi update)
#   3. Hermes itself, its hub skills and plugins             (hermes update)
#   4. the Claude Code and Codex CLIs                        (claude/codex update)
#
# Run by cron daily on every host, and by hand when a new version is published.
#
# Usage: update-agent-tooling.sh [-n|--dry-run] [--no-clis] [-q|--quiet]
#   --no-clis   skip the Claude Code and Codex app upgrades, do everything else
#   --no-hermes skip the Hermes self-update (safe while a session is open)
#   -q          only print failures and the final summary
#
# Exit 0 when every step succeeded, 1 when any failed (the rest still ran).
set -uo pipefail

DRY=0; CLIS=1; QUIET=0; HERMES=1
for arg in "$@"; do
  case "$arg" in
    -n|--dry-run) DRY=1 ;;
    --no-clis)    CLIS=0 ;;
    --no-hermes)  HERMES=0 ;;
    -q|--quiet)   QUIET=1 ;;
    -h|--help)    sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)            printf 'error: unknown argument %s (try --help)\n' "$arg" >&2; exit 2 ;;
  esac
done

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PATH="$HOME/.local/bin:$PATH"     # pipx/npm installs, even under cron/ssh
# cron has no login PATH; Pi (and some CLIs) are node scripts. Prefer Node 22.
if [ -d "$HOME/.nvm/versions/node" ]; then
  nb=$(ls -d "$HOME"/.nvm/versions/node/v22*/bin 2>/dev/null | sort -V | tail -1)
  [ -n "$nb" ] || nb=$(ls -d "$HOME"/.nvm/versions/node/*/bin 2>/dev/null | sort -V | tail -1)
  [ -n "$nb" ] && PATH="$nb:$PATH"
fi
FAILED=(); SKIPPED=()

say() { [ "$QUIET" = 1 ] && return 0; printf '%s\n' "$*"; }
step() { say ""; say "== $*"; }

# run LABEL CMD... — record failures instead of aborting, so one broken tool
# never blocks the others.
run() {
  local label="$1"; shift
  if [ "$DRY" = 1 ]; then say "   [dry-run] $*"; return 0; fi
  say "   \$ $*"
  if "$@" >/tmp/agent-tooling-step.$$ 2>&1; then
    [ "$QUIET" = 1 ] || tail -3 /tmp/agent-tooling-step.$$ | sed 's/^/     /'
  else
    local rc=$?
    FAILED+=("$label")
    printf '%s: FAILED (exit %s)\n' "$label" "$rc" >&2
    sed 's/^/     /' /tmp/agent-tooling-step.$$ | tail -15 >&2
  fi
  rm -f /tmp/agent-tooling-step.$$
}

started=$(date '+%Y-%m-%d %H:%M:%S %Z')
say "agent tooling update on $(hostname) — $started"
[ "$DRY" = 1 ] && say "   (dry run: nothing will change)"

# 1. skills, plugin marketplaces, docs-cli -----------------------------------
step "skills, plugin marketplaces, docs-cli"
if [ -x "$HERE/update-skills.sh" ]; then
  run "update-skills.sh" "$HERE/update-skills.sh"
elif [ -x "$HOME/opt/personal-skill-marketplace/update-skills.sh" ]; then
  run "update-skills.sh" "$HOME/opt/personal-skill-marketplace/update-skills.sh"
else
  FAILED+=("update-skills.sh"); say "   !! update-skills.sh not found"
fi

# 2. Pi ----------------------------------------------------------------------
step "Pi"
if command -v pi >/dev/null 2>&1; then
  run "pi update --all"    pi update --all
  run "pi update --models" pi update --models
else
  SKIPPED+=("pi (not installed)"); say "   -- pi not installed here"
fi

# 3. Hermes ------------------------------------------------------------------
step "Hermes"
if [ "$HERMES" = 0 ]; then
  say "   -- --no-hermes: Hermes left alone"
elif command -v hermes >/dev/null 2>&1; then
  # --yes: no prompt; the gateway restarts so the new code is what runs.
  run "hermes update"        hermes update --yes
  run "hermes skills update" hermes skills update
  run "hermes plugins update" hermes plugins update
else
  SKIPPED+=("hermes (not installed)"); say "   -- hermes not installed here"
fi

# 4. Claude Code and Codex CLIs ---------------------------------------------
step "CLI apps"
if [ "$CLIS" = 1 ]; then
  if command -v claude >/dev/null 2>&1; then
    run "claude update" claude update
  else
    SKIPPED+=("claude (not installed)"); say "   -- claude not installed here"
  fi
  if command -v codex >/dev/null 2>&1; then
    run "codex update" codex update
  else
    SKIPPED+=("codex (not installed)"); say "   -- codex not installed here"
  fi
else
  say "   -- --no-clis: Claude Code and Codex left alone"
fi

# 5. summary -----------------------------------------------------------------
step "versions"
for t in claude codex pi hermes docs; do
  if command -v "$t" >/dev/null 2>&1; then
    v="$("$t" --version 2>&1 | head -1)"
    say "   $t: $v"
  else
    say "   $t: absent"
  fi
done
say ""
say "finished in $(( $(date +%s) - $(date -d "$started" +%s) ))s"
[ "${#SKIPPED[@]}" -gt 0 ] && say "skipped: ${SKIPPED[*]}"
if [ "${#FAILED[@]}" -gt 0 ]; then
  say "FAILED: ${FAILED[*]}"
  exit 1
fi
exit 0
