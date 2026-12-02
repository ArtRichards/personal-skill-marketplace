#!/usr/bin/env bash
# Update every ArtRichards-authored skill on this host, from all three sources:
#   1. the personal-skill-marketplace clone (skills symlinked by install-skills.sh,
#      or installed as a Claude plugin marketplace - both shapes handled)
#   2. the agent-playbook-suite plugin (Claude Code and Codex, whichever is installed)
#   3. the docs-cli pip package the suite depends on (only if already installed)
#
# Usage: update-skills.sh [-n|--dry-run] [-h|--help]
#
# Git access is over SSH only (git@github.com:...); nothing here needs a token.
# If a clone still has an https://github.com URL, the global
# url."git@github.com:".insteadOf rule rewrites it, so pulls still work.
# Safe to re-run. Say "update my ArtRichards skills" to an agent and it runs this.
set -uo pipefail

DRY=0
for arg in "$@"; do
  case "$arg" in
    -n|--dry-run) DRY=1 ;;
    -h|--help)    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)            printf 'error: unknown argument %s (try --help)\n' "$arg" >&2; exit 2 ;;
  esac
done

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CANONICAL="$HOME/opt/personal-skill-marketplace"
export PATH="$HOME/.local/bin:$PATH"   # pipx / npm-global installs (docs, codex, claude) even over non-login ssh
step() { printf '\n== %s\n' "$*"; }
run()  { if [ "$DRY" = 1 ]; then printf '   [dry-run] %s\n' "$*"; else "$@"; fi; }

is_clone() {
  [ -d "$1/.git" ] || return 1
  case "$(git -C "$1" remote get-url origin 2>/dev/null)" in
    *personal-skill-marketplace*) return 0 ;;
    *) return 1 ;;
  esac
}

# Pick the clone to update: the documented one wins, then wherever this script is.
# Several paths can be the same checkout (running from the canonical clone makes
# $HERE == $CANONICAL), so resolve and de-duplicate before choosing.
CLONES=()
add_clone() {
  is_clone "$1" || return 0
  local rp e
  rp=$(readlink -f "$1")
  for e in ${CLONES[@]+"${CLONES[@]}"}; do
    [ "$e" = "$rp" ] && return 0
  done
  CLONES+=("$rp")
}
add_clone "$CANONICAL"
add_clone "$HERE"
add_clone "$HOME/.claude/plugins/marketplaces/personal-skill-marketplace"
add_clone "$HOME/.codex/.tmp/marketplaces/personal-skill-marketplace"

if [ "${#CLONES[@]}" -eq 0 ]; then
  printf '!! no personal-skill-marketplace clone found. Looked in:\n     %s\n' \
    "$CANONICAL" "$HERE" \
    "$HOME/.claude/plugins/marketplaces/personal-skill-marketplace" >&2
  printf '   Clone it: git clone git@github.com:ArtRichards/personal-skill-marketplace.git %s\n' "$CANONICAL" >&2
  exit 1
fi

REPO=${CLONES[0]}

step "personal-skill-marketplace: pull + relink"
printf '   clone: %s\n' "$REPO"

# A second checkout silently goes stale and sends agents to the wrong copy.
if [ "${#CLONES[@]}" -gt 1 ]; then
  printf '   !! other clones of this repo exist on this host - they go stale silently:\n'
  for d in "${CLONES[@]:1}"; do
    printf '      %s  (%s)\n' "$d" "$(git -C "$d" log --oneline -1 2>/dev/null)"
  done
  printf '      canonical is %s; delete the others once nothing points into them\n' "$CANONICAL"
fi

if git -C "$REPO" diff --quiet && git -C "$REPO" diff --cached --quiet; then
  run git -C "$REPO" pull --ff-only \
    || printf '!! pull failed (offline or diverged); continuing with the local copy\n'
else
  printf '!! uncommitted changes in %s; skipping pull. Commit/push them, then re-run.\n' "$REPO"
fi

# Two install shapes for this repo: symlinks into ~/.claude/skills, or a plugin
# marketplace (which has its own generated cache and must be refreshed through
# the CLI, not by editing the clone the agent reads from).
registered=0
km="$HOME/.claude/plugins/known_marketplaces.json"
if [ -r "$km" ] && grep -q '"personal-skill-marketplace"' "$km"; then
  registered=1
fi

if [ "$registered" = 1 ]; then
  printf '   installed as a plugin marketplace; refreshing it through the CLI\n'
  if command -v claude >/dev/null 2>&1; then
    run claude plugin marketplace update personal-skill-marketplace || true
  else
    printf '   !! claude CLI not found; update the marketplace by hand\n'
  fi
else
  [ -x "$REPO/install-skills.sh" ] && run "$REPO/install-skills.sh"
fi

if command -v claude >/dev/null 2>&1; then
  claude_plugins="$(claude plugin list 2>&1 || true)"   # capture first: the CLI may exit non-zero after printing
  if grep -q "agent-playbook-suite@agent-playbook-suite" <<<"$claude_plugins"; then
    step "Claude Code: agent-playbook-suite"
    run claude plugin marketplace update agent-playbook-suite || true
    run claude plugin update agent-playbook-suite@agent-playbook-suite || true
  else
    echo "-- Claude Code: agent-playbook-suite not installed here; skipping"
  fi
fi

if command -v codex >/dev/null 2>&1; then
  codex_plugins="$(codex plugin list 2>&1 || true)"     # codex exits 101 after a successful listing
  if grep -q "agent-playbook-suite@agent-playbook-suite" <<<"$codex_plugins"; then
    step "Codex: agent-playbook-suite marketplace"
    run codex plugin marketplace upgrade agent-playbook-suite || true
    echo "   (if Codex keeps the old copy: codex plugin remove agent-playbook-suite@agent-playbook-suite && codex plugin add agent-playbook-suite@agent-playbook-suite)"
  else
    echo "-- Codex: agent-playbook-suite not installed here; skipping"
  fi
fi

if command -v pipx >/dev/null 2>&1 && pipx list 2>/dev/null | grep -q "package docs-cli"; then
  step "docs-cli (pipx)"
  run pipx upgrade docs-cli && run docs --version
elif python3 -m pip show docs-cli >/dev/null 2>&1; then
  step "docs-cli (pip)"
  run python3 -m pip install --quiet --upgrade docs-cli && run docs --version
else
  echo "-- docs-cli not installed here; skipping"
fi

step "done — restart Claude Code / Codex so the skill index reloads"
