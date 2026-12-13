#!/usr/bin/env bash
# Link every skill in this clone into ~/.claude/skills (and ~/.codex/skills if present).
# Convention for ArtRichards-authored skills: one clone at ~/opt/personal-skill-marketplace
# per host, skills symlinked from it, updates via `git pull`. Do NOT also install the
# same plugins through `claude plugin install` on that host — the skills would appear twice.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
link_into() {
  local target_dir="$1"
  [ -d "$target_dir" ] || return 0
  # prune links into this clone whose skill no longer exists (retired plugins)
  for l in "$target_dir"/*; do
    [ -L "$l" ] || continue
    case "$(readlink "$l")" in "$REPO"/*|"$HOME"/opt/personal-skill-marketplace/*) [ -e "$l" ] || { rm "$l"; echo "prune   $l"; } ;; esac
  done
  for skill in "$REPO"/plugins/*/skills/*/; do
    skill="${skill%/}"
    [ -f "$skill/SKILL.md" ] || continue
    name="$(basename "$skill")"
    dest="$target_dir/$name"
    if [ -L "$dest" ]; then
      [ "$(readlink -f "$dest")" = "$(readlink -f "$skill")" ] && { echo "ok      $dest"; continue; }
      ln -sfn "$skill" "$dest"; echo "relink  $dest"
    elif [ -e "$dest" ]; then
      echo "SKIP    $dest exists and is not a symlink; remove it by hand to adopt the clone" >&2
    else
      ln -s "$skill" "$dest"; echo "link    $dest -> $skill"
    fi
  done
}
link_into "$HOME/.claude/skills"
link_into "$HOME/.codex/skills"
# Pi reads user skills from its agent dir, not ~/.claude/skills.
if [ -d "$HOME/.pi/agent" ]; then
  mkdir -p "$HOME/.pi/agent/skills"
  link_into "$HOME/.pi/agent/skills"
fi
# Hermes reads its own skills dirs, per profile; link under an `artrichards`
# category so these never collide with built-in or hub skills of the same name.
if [ -d "$HOME/.hermes" ]; then
  mkdir -p "$HOME/.hermes/skills/artrichards"
  link_into "$HOME/.hermes/skills/artrichards"
  for p in "$HOME"/.hermes/profiles/*/skills; do
    [ -d "$p" ] || continue
    mkdir -p "$p/artrichards"
    link_into "$p/artrichards"
  done
fi
# Enable the repo's pre-commit manifest check in this clone, so a version
# mismatch is caught before it reaches main (and before CI emails about it).
if [ -d "$REPO/.githooks" ]; then
  git -C "$REPO" config core.hooksPath .githooks
  echo "hooks   $REPO -> .githooks (pre-commit runs scripts/validate-manifests.py)"
fi
