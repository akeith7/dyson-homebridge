#!/usr/bin/env bash
# Everyday Matterbridge commands on macOS.
#
# Usage: scripts/mb.sh <command>
#   restart     Restart Matterbridge (needs sudo)
#   start       Start the service (needs sudo)
#   stop        Stop the service (needs sudo)
#   status      Show whether Matterbridge is running
#   logs        Follow the Matterbridge log
#   reinstall   Write the launchd job again on nvm's Node and reload it.
#               Use after a Node.js upgrade. Your settings are kept.
#   codes       Print the robot's own Matter pairing code from the log
#   codes --bridge
#               Print the Matterbridge bridge's code, for air purifiers
#   protect     Make Matterbridge's data readable by your account only
#   ui          Open the Matterbridge UI in your browser
#
# Set MB_NODE_MAJOR to use Node 22 or 26 instead of 24.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

usage() { print_help "${BASH_SOURCE[0]}"; }

need_toolchain() {
  load_nvm || die "nvm isn't installed. Run scripts/setup.sh first."
  resolve_toolchain "${MB_NODE_MAJOR:-$NODE_MAJOR_DEFAULT}" \
    || die "Node.js ${MB_NODE_MAJOR:-$NODE_MAJOR_DEFAULT} isn't installed with nvm. Run scripts/setup.sh first."
  [ -e "$MB" ] || die "Matterbridge isn't installed for $NODE. Run scripts/setup.sh first."
}

# Prints a pairing code from the log. "robot" (the default) finds the most
# recent robot node and skips the bridges: Apple Home only takes a robot
# vacuum as a standalone node. "bridge" finds the main Matterbridge bridge,
# which carries air purifiers and other non-robot devices.
print_codes() {
  local target="$1" log="${2:-$MB_LOG}"
  [ -r "$log" ] || die "Can't read $log. Has Matterbridge started once?"
  local result
  result="$(sed -E $'s/\033\\[[0-9;]*m//g' "$log" | awk -v want="$target" -v bridge="Matterbridge" -v plugin="$PLUGIN_NAME" '
    function node_name(line,   s) {
      s = line; sub(/.*Server node for /, "", s); sub(/ is .*/, "", s); return s
    }
    function wanted(n) {
      return want == "bridge" ? n == bridge : (n != bridge && n != plugin)
    }
    /Server node for .* is not commissioned/ {
      n = node_name($0)
      if (!wanted(n)) { cur = ""; next }
      cur = n; name = n; state = "open"; qr = ""; code = ""; next
    }
    /Server node for .* is already commissioned/ {
      n = node_name($0)
      if (!wanted(n)) next
      cur = ""; name = n; state = "paired"; qr = ""; code = ""; next
    }
    cur != "" && /QR Code URL:/ { qr = $0; sub(/.*QR Code URL: */, "", qr); next }
    cur != "" && /Manual pairing code/ {
      code = $0; sub(/.*Manual pairing code:? */, "", code); sub(/[^0-9].*/, "", code)
      cur = ""; next
    }
    END {
      if (name == "") exit
      print state; print name; print code; print qr
    }
  ')"
  local label="Robot" what="the robot"
  [ "$target" = "bridge" ] && { label="Bridge"; what="the Matterbridge bridge"; }
  if [ -z "$result" ]; then
    if [ "$target" = "bridge" ]; then
      warn "No Matterbridge bridge in $log yet. Restart Matterbridge, then try again."
    else
      warn "No robot vacuum in $log yet."
      warn "Sign in to MyDyson in the plugin config, then restart Matterbridge (docs/setup-guide.md, Step 4)."
    fi
    return 1
  fi
  local state name code qr
  state="$(printf '%s\n' "$result" | sed -n 1p)"
  name="$(printf '%s\n' "$result" | sed -n 2p)"
  code="$(printf '%s\n' "$result" | sed -n 3p)"
  qr="$(printf '%s\n' "$result" | sed -n 4p)"
  if [ "$state" = "paired" ]; then
    ok "$name is already paired with a Matter controller, such as Apple Home."
    info "To pair it again, remove it from Home first, then restart Matterbridge."
    return 0
  fi
  printf '%s%-13s%s %s\n' "$C_BOLD" "$label:" "$C_RESET" "$name"
  if [ "${#code}" -eq 11 ]; then
    printf '%sManual code:%s  %s-%s-%s\n' "$C_BOLD" "$C_RESET" "${code:0:4}" "${code:4:3}" "${code:7:4}"
  else
    printf '%sManual code:%s  %s\n' "$C_BOLD" "$C_RESET" "${code:-not in log yet}"
  fi
  [ -n "$qr" ] && printf '%sQR code:%s      %s\n' "$C_BOLD" "$C_RESET" "$qr"
  printf '\nIn Home, tap Add (+), Add Accessory, More options, then choose %s or enter the manual code.\n' "$what"
  if [ "$target" = "bridge" ]; then
    printf 'Pair the bridge once: your air purifier, and any other non-robot Dyson devices, appear through it.\n'
  fi
  printf 'Anyone with this code on your network can add %s. Don'"'"'t share it.\n' "$what"
}

cmd="${1:-}"
case "$cmd" in
  restart|start)
    if [ "$cmd" = "start" ] && ! sudo launchctl print "system/$LAUNCHD_LABEL" >/dev/null 2>&1; then
      run sudo launchctl bootstrap system "$LAUNCHD_PLIST"
    fi
    run sudo launchctl kickstart -k "system/$LAUNCHD_LABEL"
    ;;
  stop)
    run sudo launchctl bootout "system/$LAUNCHD_LABEL"
    ;;
  status)
    if pgrep -f "matterbridge.*--service" >/dev/null 2>&1; then
      ok "Matterbridge is running (pid $(pgrep -f "matterbridge.*--service" | head -n 1)). UI: $MB_UI_URL"
    else
      fail "Matterbridge isn't running. Start it with: scripts/mb.sh start"
      exit 1
    fi
    ;;
  logs)
    run tail -n 100 -f "$MB_LOG" "$MB_ERR"
    ;;
  reinstall)
    need_toolchain
    info "Writing the service for $NODE. Your settings in $MB_DIR are kept."
    install_service
    ;;
  codes)
    if [ "${2:-}" = "--bridge" ]; then print_codes bridge "${3:-}"; else print_codes robot "${2:-}"; fi
    ;;
  protect)
    [ -d "$MB_DIR" ] || die "$MB_DIR doesn't exist yet. Start Matterbridge once first."
    protect_data
    ok "Only your account can read $MB_DIR"
    ;;
  ui)
    run open "$MB_UI_URL"
    ;;
  ""|-h|--help|help)
    usage
    ;;
  *)
    usage >&2
    die "Unknown command: $cmd"
    ;;
esac
