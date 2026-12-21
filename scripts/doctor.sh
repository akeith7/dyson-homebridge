#!/usr/bin/env bash
# Checks a Matterbridge install for a Dyson robot and explains anything off.
# It only reads; it changes nothing.
#
# Usage: scripts/doctor.sh [--no-log]
#   --no-log   Skip reading the Matterbridge log
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

READ_LOG=1
case "${1:-}" in
  --no-log) READ_LOG=0 ;;
  -h|--help) print_help "${BASH_SOURCE[0]}"; exit 0 ;;
esac

problems=0
bad() { fail "$*"; problems=$((problems + 1)); }

step "This Mac"
if is_macos; then
  ok "macOS $(sw_vers -productVersion 2>/dev/null || echo)"
  ac_sleep="$(pmset -g custom 2>/dev/null | awk '/^AC Power/ { ac = 1; next } /Power:$/ { ac = 0 } ac && $1 == "sleep" { print $2; exit }')"
  if [ "$ac_sleep" = "0" ]; then
    ok "The Mac doesn't sleep on power"
  else
    bad "The Mac sleeps after ${ac_sleep:-?} minutes on power, so the robot drops out of Home. Fix: sudo pmset -c sleep 0"
  fi
else
  warn "Not macOS. These checks are written for a Mac."
fi

step "Node.js"
NODE=""
if load_nvm; then
  ok "nvm is installed"
  major="${MB_NODE_MAJOR:-$NODE_MAJOR_DEFAULT}"
  if resolve_toolchain "$major"; then
    v="$("$NODE" -v)"
    if node_version_ok "$v"; then
      ok "Node.js $v: $NODE"
    else
      bad "Node.js $v is older than $(node_min_for_major "$major"), which the plugin needs. Fix: scripts/setup.sh"
    fi
  else
    bad "Node.js $major isn't installed with nvm. Fix: scripts/setup.sh"
  fi
else
  bad "nvm isn't installed or NVM_DIR points to the wrong folder. Check the NVM_DIR line in ~/.zshrc."
fi

step "Matterbridge"
if [ -n "$NODE" ]; then
  mb_version="$(pkg_version matterbridge)"
  if [ -z "$mb_version" ]; then
    bad "Matterbridge isn't installed for $NODE. Fix: scripts/setup.sh"
  elif ! version_ge "$mb_version" "$MATTERBRIDGE_MIN_VERSION"; then
    bad "Matterbridge $mb_version is older than $MATTERBRIDGE_MIN_VERSION. Fix: scripts/setup.sh --upgrade"
  else
    ok "Matterbridge $mb_version"
  fi
  plugin_version="$(pkg_version "$PLUGIN_NAME")"
  if [ -n "$plugin_version" ]; then
    ok "$PLUGIN_NAME $plugin_version"
  else
    bad "$PLUGIN_NAME isn't installed for $NODE. Fix: scripts/setup.sh"
  fi
fi

if [ ! -f "$LAUNCHD_PLIST" ]; then
  bad "The Matterbridge service isn't installed. Fix: scripts/setup.sh"
else
  service_node="$(service_node_path)"
  service_user="$(plist_value UserName)"
  if [ -n "$NODE" ] && [ "$service_node" != "$NODE" ]; then
    bad "The service runs $service_node, not $NODE (after a Node.js upgrade, say). Fix: scripts/mb.sh reinstall"
  else
    ok "The service runs on $service_node"
  fi
  if [ "$service_user" = "$(id -un)" ]; then
    ok "The service runs as $service_user"
  else
    warn "The service runs as ${service_user:-root}, so its data isn't in your home folder. Fix: scripts/setup.sh"
  fi
fi

if pgrep -f "matterbridge.*--service" >/dev/null 2>&1; then
  ok "Matterbridge is running"
else
  bad "Matterbridge isn't running. Fix: scripts/mb.sh start, then check the log below."
fi
if command -v curl >/dev/null 2>&1; then
  code="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$MB_UI_URL" || true)"
  if [ "${code:-000}" != "000" ]; then
    ok "The Matterbridge UI answers at $MB_UI_URL"
  else
    bad "The Matterbridge UI doesn't answer at $MB_UI_URL."
  fi
fi

step "Your private details"
if [ -d "$MB_DIR" ]; then
  mode="$(file_mode "$MB_DIR")"
  case "$mode" in
    700|500) ok "$MB_DIR is readable by your account only ($mode)" ;;
    *) warn "$MB_DIR ($mode) holds your MyDyson password and token, and other accounts on this Mac can read it. Fix: scripts/mb.sh protect" ;;
  esac
  if [ -f "$MB_PLUGIN_CONFIG" ] && grep -q '"dysonAccount"' "$MB_PLUGIN_CONFIG" 2>/dev/null; then
    ok "The plugin has MyDyson account settings"
  else
    info "No MyDyson sign-in yet. Do it in the plugin config (docs/setup-guide.md, Step 4)."
  fi
  if git -C "$MB_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    warn "$MB_DIR is inside a git repository. Don't commit or push it: it holds your password, token and pairing keys."
  fi
else
  info "$MB_DIR doesn't exist yet. Matterbridge creates it on first start."
fi

if [ -f /Library/LaunchDaemons/com.homebridge.server.plist ]; then
  step "Homebridge"
  info "Homebridge is also installed. Its Vis Nav plugin can't control a Spot+Scrub, and if it"
  info "has Matter on, it can compete for ports. See \"Remove Homebridge\" in docs/setup-guide.md."
fi

if [ "$READ_LOG" = "1" ]; then
  step "Matterbridge log"
  if [ -s "$MB_LOG" ] || [ -s "$MB_ERR" ]; then
    "$BASH" "$SCRIPT_DIR/check-log.sh" || problems=$((problems + 1))
  else
    info "No log at $MB_LOG yet."
  fi
fi

echo
if [ "$problems" -eq 0 ]; then
  printf '%sNo problems found.%s\n' "$C_GREEN" "$C_RESET"
else
  printf '%s%s problem(s) found. See the FAIL and ERROR lines above.%s\n' "$C_RED" "$problems" "$C_RESET"
fi
[ "$problems" -eq 0 ]
