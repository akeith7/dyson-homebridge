#!/usr/bin/env bash
# Reads the Homebridge log and explains the messages the guide covers:
# what each one means and what to do. Most of them are normal.
#
# Usage: scripts/check-log.sh [options] [log-file]
#   --lines <n>   Read the last n lines (default 5000)
#   --all         Read the whole log
#   -h, --help    Show this help
#
# Default log file: ~/.homebridge/homebridge.log
# Excerpts are passed through redact-log.sh, so they're safe to share.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

LINES_TO_READ=5000
LOG_FILE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --lines) LINES_TO_READ="${2:-}"; shift ;;
    --all) LINES_TO_READ=0 ;;
    -h|--help) print_help "${BASH_SOURCE[0]}"; exit 0 ;;
    -*) die "Unknown option: $1" ;;
    *) LOG_FILE="$1" ;;
  esac
  shift
done
LOG_FILE="${LOG_FILE:-$HOMEBRIDGE_LOG}"
[ -r "$LOG_FILE" ] || die "Can't read $LOG_FILE. Is Homebridge installed and has it started once?"

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
if [ "$LINES_TO_READ" = "0" ]; then
  # Strip ANSI colors so patterns match.
  sed -E $'s/\033\\[[0-9;]*m//g' "$LOG_FILE" > "$TMP"
else
  tail -n "$LINES_TO_READ" "$LOG_FILE" | sed -E $'s/\033\\[[0-9;]*m//g' > "$TMP"
fi

redact() { "$BASH" "$SCRIPT_DIR/redact-log.sh"; }

# level @@ pattern (ERE) @@ what it means @@ what to do
# Levels: error (needs action), action (do something on the vacuum),
# normal (expected, nothing to do), tip (optional).
KNOWN_MESSAGES='error@@ERR_REQUIRE_ESM@@The service runs on a Node.js older than 22.@@Reinstall the service with Node.js 24 named: scripts/hb.sh reinstall
normal@@Plugin management is not supported on your platform@@hb-service add does not work on macOS.@@Install plugins with npm instead: scripts/setup.sh does this.
normal@@This command must be executed using sudo on macOS@@Restarting the service needs admin rights.@@Use scripts/hb.sh restart, or the restart button in the Homebridge UI.
normal@@CommandInvalidInState@@Home sent Resume while the vacuum recharges mid-clean (FullCleanCharging).@@Nothing: it carries on by itself. To start over, choose Return to Dock first.
action@@Stuck \(65\)|cannot recover from a drop@@A wheel went over an edge, such as a step or rug.@@Put it back on flat floor or the dock and clear the error.
normal@@Keepalive timeout@@A short drop in the link to Dyson'"'"'s cloud.@@Nothing, if "Device is responding again" follows within seconds.
normal@@map .*is out of date@@The vacuum has not downloaded an edit you made in MyDyson.@@Nothing: it syncs by itself. Home already shows the new names.
normal@@mDNS.*utun|utun.*cannot be sent@@Matter can'"'"'t announce over a VPN tunnel.@@Nothing: your home network is unaffected.
tip@@bridge\.bind is not set@@A tip to save CPU, not an error.@@Optional: set bridge.bind in the Homebridge settings.'

found_error=0
printf '%sKnown messages in %s%s\n' "$C_BOLD" "$LOG_FILE" "$C_RESET"
matches=0
while IFS= read -r entry; do
  [ -n "$entry" ] || continue
  level="${entry%%@@*}"; rest="${entry#*@@}"
  pattern="${rest%%@@*}"; rest="${rest#*@@}"
  meaning="${rest%%@@*}"; action="${rest#*@@}"
  count="$(grep -Ec "$pattern" "$TMP" || true)"
  [ "$count" -gt 0 ] || continue
  matches=$((matches + 1))
  case "$level" in
    error)  label="${C_RED}ERROR ${C_RESET}"; found_error=1 ;;
    action) label="${C_YELLOW}ACTION${C_RESET}" ;;
    tip)    label="${C_DIM}TIP   ${C_RESET}" ;;
    *)      label="${C_GREEN}NORMAL${C_RESET}" ;;
  esac
  last="$(grep -E "$pattern" "$TMP" | tail -n 1 | redact | cut -c1-160)"
  times="times"; [ "$count" -eq 1 ] && times="time"
  printf '\n  %s  %s (seen %s %s)\n' "$label" "$meaning" "$count" "$times"
  printf '          Last: %s\n' "$last"
  printf '          Do:   %s\n' "$action"
  # A keepalive timeout without recovery is worth a closer look.
  if [ "$pattern" = "Keepalive timeout" ] && ! grep -q "Device is responding again" "$TMP"; then
    printf '          %sNo "Device is responding again" after it. Check the Mac'"'"'s network and the vacuum'"'"'s Wi-Fi.%s\n' "$C_YELLOW" "$C_RESET"
  fi
done <<EOF
$KNOWN_MESSAGES
EOF
[ "$matches" -gt 0 ] || printf '  None of the known problem messages.\n'

printf '\n%sProgress%s\n' "$C_BOLD" "$C_RESET"
check_marker() {
  local pattern="$1" good="$2" missing="$3"
  if grep -Eq "$pattern" "$TMP"; then ok "$good"; else warn "$missing"; fi
}
check_marker "Loaded plugin:? ${PLUGIN_NAME}" \
  "Homebridge loaded $PLUGIN_NAME." \
  "No \"Loaded plugin: $PLUGIN_NAME\". Install it (scripts/setup.sh) and restart Homebridge."
check_marker "standalone Matter robot vacuum" \
  "The vacuum was published as a standalone Matter robot vacuum." \
  "The vacuum hasn't been published to Matter yet. Sign in to MyDyson and enable Matter on the plugin's child bridge (docs/setup-guide.md, Step 4)."
areas="$(grep -E 'Service Area:' "$TMP" | tail -n 1 | sed -E 's/.*Service Area:[[:space:]]*//' || true)"
if [ -n "$areas" ]; then
  ok "Rooms sent to Home: $areas"
else
  info "No \"Service Area\" line yet. It appears once the plugin reads your maps and rooms."
fi

exit "$found_error"
