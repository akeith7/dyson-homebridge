#!/usr/bin/env bash
# Everyday Homebridge commands on macOS, run with nvm's Node named
# explicitly so sudo can't pick up Homebrew's Node.
#
# Usage: scripts/hb.sh <command>
#   restart     Restart the Homebridge service (needs sudo)
#   start       Start the service (needs sudo)
#   stop        Stop the service (needs sudo)
#   status      Show whether the service is running
#   logs        Follow the Homebridge log
#   reinstall   Remove and install the service again on nvm's Node.
#               Fixes ERR_REQUIRE_ESM. Your settings are kept.
#   codes       Print the vacuum's own Matter pairing code from the log
#   protect     Make config.json readable by your account only
#   ui          Open the Homebridge UI in your browser
#
# Set HB_NODE_MAJOR to use Node 22 or 26 instead of 24.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

usage() { print_help "${BASH_SOURCE[0]}"; }

need_toolchain() {
  load_nvm || die "nvm isn't installed. Run scripts/setup.sh first."
  resolve_toolchain "${HB_NODE_MAJOR:-$NODE_MAJOR_DEFAULT}" \
    || die "Node.js ${HB_NODE_MAJOR:-$NODE_MAJOR_DEFAULT} isn't installed with nvm. Run scripts/setup.sh first."
  [ -f "$HB" ] || die "hb-service isn't installed for $NODE. Run scripts/setup.sh first."
}

# Prints the commissioning-code block that follows the vacuum's
# "standalone Matter robot vacuum" line, skipping the main bridge's codes
# at the top of the log.
print_codes() {
  local log="${1:-$HOMEBRIDGE_LOG}"
  [ -r "$log" ] || die "Can't read $log."
  local block
  block="$(sed -E $'s/\033\\[[0-9;]*m//g' "$log" | awk '
    /standalone Matter robot vacuum/ { seen = 1; out = ""; grab = 0; n = 0; next }
    seen && /Commissioning codes/    { grab = 1; out = $0 "\n"; n = 0; next }
    grab {
      if (n >= 25 || $0 ~ /^[[:space:]]*$/) { grab = 0; seen = 0; last = out; next }
      out = out $0 "\n"; n++
    }
    END { if (grab) last = out; printf "%s", last }
  ')"
  if [ -z "$block" ]; then
    warn "No commissioning codes for the vacuum in $log yet."
    warn "Sign in to MyDyson and enable Matter on the plugin's child bridge, then restart Homebridge."
    return 1
  fi
  printf '%s\n' "$block"
  printf '\n%sThis is the vacuum'"'"'s own code. Enter the 11-digit Manual Code in Home > + > Add Accessory > More options.%s\n' "$C_BOLD" "$C_RESET"
  printf 'Anyone with this code on your network can add the vacuum. Don'"'"'t share it.\n'
}

cmd="${1:-}"
case "$cmd" in
  restart|start|stop)
    need_toolchain
    run sudo "$NODE" "$HB" "$cmd"
    ;;
  status)
    need_toolchain
    run "$NODE" "$HB" status
    ;;
  logs)
    run tail -n 100 -f "$HOMEBRIDGE_LOG"
    ;;
  reinstall)
    need_toolchain
    info "Reinstalling the service on $NODE. Your settings in $HOMEBRIDGE_DIR are kept."
    run sudo "$NODE" "$HB" uninstall
    run sudo "$NODE" "$HB" install
    ;;
  codes)
    print_codes "${2:-}"
    ;;
  protect)
    [ -f "$HOMEBRIDGE_DIR/config.json" ] || die "$HOMEBRIDGE_DIR/config.json doesn't exist yet."
    run chmod 600 "$HOMEBRIDGE_DIR/config.json"
    ok "Only your account can read $HOMEBRIDGE_DIR/config.json"
    ;;
  ui)
    run open "$HOMEBRIDGE_UI_URL"
    ;;
  ""|-h|--help|help)
    usage
    ;;
  *)
    usage >&2
    die "Unknown command: $cmd"
    ;;
esac
