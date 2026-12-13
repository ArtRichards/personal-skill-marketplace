#!/usr/bin/env bash
# Keep the agent-playbook-suite plugin (Claude Code and Codex) at the version
# published on GitHub, without waiting for the 04:17 daily updater.
#
#   playbook-plugin-sync.sh            # sync, print what changed
#   playbook-plugin-sync.sh --quiet    # for cron: output only on change/failure
#   playbook-plugin-sync.sh --check    # no changes; exit 1 when a host is behind
#
# Installed by the `tooling.playbook` Salt state, which also owns the 5-minute
# crontab entry. Unprivileged: it only reads GitHub and drives the two CLIs.
#
# Why a poller and not a GitHub webhook: the control node has no public
# endpoint, so a push on GitHub cannot reach the fleet directly. Polling
# raw.githubusercontent.com (no auth, no API rate limit) closes that gap.
set -uo pipefail

REPO="ArtRichards/agent-playbook-suite"
PLUGIN="agent-playbook-suite"
MARKET="${PLUGIN}@${PLUGIN}"
RAW="https://raw.githubusercontent.com/${REPO}/main/.claude-plugin/marketplace.json"
STATE_DIR="$HOME/.local/state/agent-tooling"
LOG="$STATE_DIR/playbook-sync.log"
LOCK="$STATE_DIR/playbook-sync.lock"

QUIET=0
CHECK=0
case "${1:-}" in
  --quiet) QUIET=1 ;;
  --check) CHECK=1 ;;
  --help|-h) sed -n '2,10p' "$0"; exit 0 ;;
  "") ;;
  *) echo "usage: $(basename "$0") [--quiet|--check]" >&2; exit 2 ;;
esac

export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
mkdir -p "$STATE_DIR"

log() { printf '%s %s\n' "$(date -Is)" "$*" >>"$LOG"; }
say() { [ "$QUIET" = 1 ] || printf '%s\n' "$*"; }

# One run at a time; a slow marketplace clone must not stack up behind cron.
exec 9>"$LOCK"
flock -n 9 || { log "skip: another run holds the lock"; exit 0; }

# Rotate at 1 MB so an unattended cron never grows an unbounded log.
if [ -f "$LOG" ] && [ "$(stat -c %s "$LOG")" -gt 1048576 ]; then
  tail -n 1000 "$LOG" >"$LOG.tmp" && mv "$LOG.tmp" "$LOG"
fi

ver_gt() { # ver_gt A B -> A strictly newer than B
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]
}

# The dashboard reads this: it is how fleetd learns what "current" means for a
# plugin that the fleet does not manage itself.
write_state() { # write_state published claude codex behind
  local tmp="$STATE_DIR/playbook.json.tmp.$$"
  python3 - "$PLUGIN" "$1" "$2" "$3" "$4" "$tmp" <<'PY'
import json, socket, sys, time
plugin, published, claude, codex, behind, path = sys.argv[1:7]
payload = {
    "plugin": plugin,
    "published": published,
    "claude": claude,
    "codex": codex,
    "behind": behind == "1",
    "host": socket.gethostname(),
    "checked_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
}
with open(path, "w") as fh:
    json.dump(payload, fh, indent=2, sort_keys=True)
PY
  if [ -s "$tmp" ]; then
    mv -f "$tmp" "$STATE_DIR/playbook.json" 2>/dev/null && return 0
  fi
  rm -f "$tmp"
  log "warn: could not write $STATE_DIR/playbook.json"
  return 1
}

published_version() {
  local body
  body=$(curl -fsS --max-time 15 --retry 2 --retry-delay 1 "$RAW" 2>/dev/null) || return 1
  printf '%s' "$body" | python3 -c '
import json, sys
data = json.load(sys.stdin)
name = sys.argv[1]
for plugin in data.get("plugins", []):
    if plugin.get("name") == name:
        print(plugin.get("version", ""))
        break
else:
    raise SystemExit("plugin %s not in marketplace.json" % name)
' "$PLUGIN" 2>/dev/null
}

# Installed versions, printed as "claude=<ver or -> codex=<ver or ->".
installed_versions() {
  python3 - "$PLUGIN" <<'PY'
import glob, json, os, re, sys

plugin = sys.argv[1]
home = os.path.expanduser("~")
claude = "-"
try:
    with open(os.path.join(home, ".claude", "plugins", "installed_plugins.json")) as fh:
        data = json.load(fh)
    records = data.get("plugins", {}).get("%s@%s" % (plugin, plugin)) or []
    usable = [r for r in records if r.get("version")]
    if usable:
        usable.sort(key=lambda r: r.get("lastUpdated") or "")
        claude = usable[-1]["version"]
except FileNotFoundError:
    pass
except Exception as exc:
    claude = "?"

codex = "-"
best = None
pattern = os.path.join(home, ".codex", "plugins", "cache", plugin, plugin, "*")
for path in glob.glob(pattern):
    name = os.path.basename(path)
    if not os.path.isdir(path) or not re.match(r"^\d", name):
        continue
    key = [int(p) for p in re.findall(r"\d+", name)]
    if best is None or key > best[0]:
        best = (key, name)
if best:
    codex = best[1]

print("claude=%s codex=%s" % (claude, codex))
PY
}

report() { # report old claude-new codex-new
  local old="$1" cn="$2" kx="$3"
  log "synced $PLUGIN -> claude=$cn codex=$kx (was $old)"
  say "agent-playbook-suite: updated to claude=$cn codex=$kx (was $old)"
}

main() {
  local want cur old claude_now codex_now rc=0
  want=$(published_version) || {
    log "error: cannot read published version from $RAW"
    say "agent-playbook-suite: cannot read published version (network or GitHub error)"
    return 3
  }
  [ -n "$want" ] || { log "error: empty published version"; return 3; }

  cur=$(installed_versions)
  old="$cur"
  claude_now=${cur#*claude=}; claude_now=${claude_now%% *}
  codex_now=${cur##*codex=}

  local need_claude=0 need_codex=0
  if [ "$claude_now" = "-" ]; then
    : # channel not installed on this host
  elif ver_gt "$want" "$claude_now"; then
    need_claude=1
  fi
  if [ "$codex_now" = "-" ]; then
    :
  elif ver_gt "$want" "$codex_now"; then
    need_codex=1
  fi

  if [ "$CHECK" = 1 ]; then
    if [ "$need_claude$need_codex" = "00" ]; then
      write_state "$want" "$claude_now" "$codex_now" 0
      say "agent-playbook-suite: current at $want (claude=$claude_now codex=$codex_now)"
      return 0
    fi
    write_state "$want" "$claude_now" "$codex_now" 1
    say "agent-playbook-suite: behind published $want (claude=$claude_now codex=$codex_now)"
    return 1
  fi

  if [ "$need_claude$need_codex" = "00" ]; then
    write_state "$want" "$claude_now" "$codex_now" 0
    [ "$QUIET" = 1 ] || say "agent-playbook-suite: current at $want"
    return 0
  fi

  if [ "$need_claude" = 1 ] && command -v claude >/dev/null 2>&1; then
    log "update claude: $claude_now -> $want"
    timeout 300 claude plugin marketplace update "$PLUGIN" >>"$LOG" 2>&1
    timeout 300 claude plugin update "$MARKET" >>"$LOG" 2>&1
  fi
  if [ "$need_codex" = 1 ] && command -v codex >/dev/null 2>&1; then
    log "update codex: $codex_now -> $want"
    timeout 300 codex plugin marketplace upgrade "$PLUGIN" >>"$LOG" 2>&1
  fi

  # Verify rather than trust the CLIs' exit status: `codex plugin list` is
  # known to exit 101 after printing, and claude prints-and-fails on some paths.
  cur=$(installed_versions)
  claude_now=${cur#*claude=}; claude_now=${claude_now%% *}
  codex_now=${cur##*codex=}

  if [ "$need_claude" = 1 ] && [ "$claude_now" != "$want" ]; then
    log "error: claude still at $claude_now after update (wanted $want)"
    rc=1
  fi
  if [ "$need_codex" = 1 ] && [ "$codex_now" != "$want" ]; then
    log "error: codex still at $codex_now after update (wanted $want)"
    rc=1
  fi

  if [ "$rc" = 0 ]; then
    write_state "$want" "$claude_now" "$codex_now" 0
    report "$old" "$claude_now" "$codex_now"
  else
    write_state "$want" "$claude_now" "$codex_now" 1
    say "agent-playbook-suite: update to $want did not take (claude=$claude_now codex=$codex_now); see $LOG"
  fi
  return "$rc"
}

main
exit $?
