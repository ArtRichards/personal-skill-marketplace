#!/usr/bin/env python3
"""Validate every manifest in the marketplace, in one place.

Run by CI (.github/workflows/validate.yml) and by the pre-commit hook
(.githooks/pre-commit), so the same rules gate local commits and pushes.

Rules:
  * every manifest parses as JSON
  * Claude and Codex marketplace plugin lists match plugins/ on disk
  * each plugin's three version fields agree:
      plugins/<p>/.claude-plugin/plugin.json
      plugins/<p>/.codex-plugin/plugin.json
      .claude-plugin/marketplace.json entry
  * each skills/ dir is non-empty and every skill (except _shared) has SKILL.md
  * no nested .git directories under plugins/

Fix a version mismatch with: scripts/bump-version.sh <plugin> <x.y.z>
"""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLAUDE_MARKETPLACE = ROOT / ".claude-plugin" / "marketplace.json"
CODEX_MARKETPLACE = ROOT / ".agents" / "plugins" / "marketplace.json"

errors = []


def load_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        errors.append(f"{path.relative_to(ROOT)}: missing")
    except json.JSONDecodeError as exc:
        errors.append(f"{path.relative_to(ROOT)}: invalid JSON ({exc})")
    return None


def version_of(manifest_path):
    data = load_json(manifest_path)
    if data is None:
        return None
    if "version" not in data:
        errors.append(f"{manifest_path.relative_to(ROOT)}: no \u201cversion\u201d field")
        return None
    return data["version"]


def names(entries, label):
    missing = [e for e in entries if "name" not in e]
    if missing:
        errors.append(f"{label}: plugin entry without \u201cname\u201d")
    return {e["name"] for e in entries if "name" in e}


def main():
    claude = load_json(CLAUDE_MARKETPLACE)
    codex = load_json(CODEX_MARKETPLACE)
    if claude is None or codex is None:
        return report()

    on_disk = {p.name for p in (ROOT / "plugins").iterdir() if p.is_dir()}
    listed_claude = names(claude.get("plugins", []), ".claude-plugin/marketplace.json")
    listed_codex = names(codex.get("plugins", []), ".agents/plugins/marketplace.json")

    for label, listed in (
        (".claude-plugin/marketplace.json", listed_claude),
        (".agents/plugins/marketplace.json", listed_codex),
    ):
        if listed != on_disk:
            errors.append(
                f"{label} vs plugins/ on disk: "
                f"only listed={sorted(listed - on_disk)} "
                f"only on disk={sorted(on_disk - listed)}"
            )

    for plugin in sorted(on_disk):
        root = ROOT / "plugins" / plugin
        versions = {
            ".claude-plugin/plugin.json": version_of(
                root / ".claude-plugin" / "plugin.json"
            ),
            ".codex-plugin/plugin.json": version_of(
                root / ".codex-plugin" / "plugin.json"
            ),
        }
        entry = next(
            (e for e in claude.get("plugins", []) if e.get("name") == plugin), None
        )
        if entry is None:
            errors.append(f"{plugin}: missing from .claude-plugin/marketplace.json")
        else:
            versions[".claude-plugin/marketplace.json"] = entry.get("version")

        known = {k: v for k, v in versions.items() if v is not None}
        if len(set(known.values())) > 1:
            detail = ", ".join(f"{k}={v}" for k, v in known.items())
            errors.append(
                f"{plugin}: version mismatch \u2014 {detail} "
                f"(fix: scripts/bump-version.sh {plugin} <x.y.z>)"
            )

        skills = root / "skills"
        if not skills.is_dir():
            errors.append(f"{plugin}: no skills/ directory")
            continue
        skill_dirs = [p for p in skills.iterdir() if p.is_dir()]
        if not skill_dirs:
            errors.append(f"{plugin}: no skill directories under skills/")
        for skill in skill_dirs:
            if skill.name != "_shared" and not (skill / "SKILL.md").exists():
                errors.append(f"{skill.relative_to(ROOT)}: missing SKILL.md")

    nested_git = [str(p.relative_to(ROOT)) for p in (ROOT / "plugins").rglob(".git")]
    if nested_git:
        errors.append(f"nested .git dirs are not allowed: {nested_git}")

    return report()


def report():
    if errors:
        for err in errors:
            print(f"error: {err}", file=sys.stderr)
        print(f"\n{len(errors)} problem(s) found.", file=sys.stderr)
        return 1
    print("manifests OK: names, versions and skill payloads all consistent")
    return 0


if __name__ == "__main__":
    sys.exit(main())
