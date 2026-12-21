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

# Prints the pairing code of the most recent robot node in the log. The
# main "Matterbridge" bridge and the plugin's own bridge are skipped: Apple
# Home only takes a robot vacuum as a standalone node.
print_codes() {
  local log="${1:-$MB_LOG}"
  [ -r "$log" ] || die "Can't read $log. Has Matterbridge started once?"
  local result
  result="$(sed -E $'s/\033\\[[0-9;]*m//g' "$log" | awk -v skip1="Matterbridge" -v skip2="$PLUGIN_NAME" '
    function node_name(line,   s) {
      s = line; sub(/.*Server node for /, "", s); sub(/ is .*/, "", s); return s
    }
    /Server node for .* is not commissioned/ {
      n = node_name($0)
      if (n == skip1 || n == skip2) { cur = ""; next }
      cur = n; name = n; state = "open"; qr = ""; code = ""; next
    }
    /Server node for .* is already commissioned/ {
      n = node_name($0)
      if (n == skip1 || n == skip2) next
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
  if [ -z "$result" ]; then
    warn "No robot vacuum in $log yet."
    warn "Sign in to MyDyson in the plugin config, then restart Matterbridge (docs/setup-guide.md, Step 4)."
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
  printf '%sRobot:%s        %s\n' "$C_BOLD" "$C_RESET" "$name"
  if [ "${#code}" -eq 11 ]; then
    printf '%sManual code:%s  %s-%s-%s\n' "$C_BOLD" "$C_RESET" "${code:0:4}" "${code:4:3}" "${code:7:4}"
  else
    printf '%sManual code:%s  %s\n' "$C_BOLD" "$C_RESET" "${code:-not in log yet}"
  fi
  [ -n "$qr" ] && printf '%sQR code:%s      %s\n' "$C_BOLD" "$C_RESET" "$qr"
  printf '\nIn Home, tap Add (+), Add Accessory, More options, then choose the robot or enter the manual code.\n'
  printf 'Anyone with this code on your network can add the robot. Don'"'"'t share it.\n'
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
    print_codes "${2:-}"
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
