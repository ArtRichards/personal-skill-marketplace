#!/usr/bin/env bash
# Bump one plugin's version everywhere it is declared, then validate.
#
#   scripts/bump-version.sh <plugin> <x.y.z>
#
# The version lives in three files per plugin. Editing them by hand is how
# update-system-status drifted to 0.1.4/0.1.5 and broke the Validate
# marketplace workflow on every push to main. Use this instead.
set -euo pipefail

usage() {
  echo "usage: $(basename "$0") <plugin> <x.y.z>" >&2
  exit 2
}

[ $# -eq 2 ] || usage
plugin=$1
version=$2

[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "error: version '$version' is not x.y.z" >&2
  exit 2
}

root=$(git rev-parse --show-toplevel)
cd "$root"

[ -d "plugins/$plugin" ] || {
  echo "error: no such plugin: plugins/$plugin" >&2
  echo "plugins: $(ls -1 plugins | tr '\n' ' ')" >&2
  exit 2
}

python3 - "$plugin" "$version" <<'PY'
import json
import sys
from pathlib import Path

plugin, version = sys.argv[1], sys.argv[2]
targets = [
    Path("plugins") / plugin / ".claude-plugin" / "plugin.json",
    Path("plugins") / plugin / ".codex-plugin" / "plugin.json",
    Path(".claude-plugin") / "marketplace.json",
]

for path in targets:
    data = json.loads(path.read_text(encoding="utf-8"))
    if path.name == "marketplace.json":
        entry = next((p for p in data["plugins"] if p.get("name") == plugin), None)
        if entry is None:
            sys.exit(f"error: {plugin} not listed in {path}")
        entry["version"] = version
    else:
        data["version"] = version
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"  {path} -> {version}")
PY

echo
python3 scripts/validate-manifests.py
echo
echo "Next: commit, then tag the release:"
echo "  git tag -a $plugin-v$version -m \"$plugin $version\""
