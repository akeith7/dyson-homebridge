#!/usr/bin/env bash
# Checks a Homebridge install against the guide and explains anything off.
# It only reads; it changes nothing.
#
# Usage: scripts/doctor.sh [--no-log]
#   --no-log   Skip reading the Homebridge log
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

READ_LOG=1
[ "${1:-}" = "--no-log" ] && READ_LOG=0
if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  print_help "${BASH_SOURCE[0]}"; exit 0
fi

problems=0
bad() { fail "$*"; problems=$((problems + 1)); }

file_mode() {
  stat -f '%Lp' "$1" 2>/dev/null || stat -c '%a' "$1" 2>/dev/null
}

step "This Mac"
if is_macos; then
  ok "macOS $(sw_vers -productVersion 2>/dev/null || echo)"
  ac_sleep="$(pmset -g custom 2>/dev/null | awk '/^AC Power/ { ac = 1; next } /Power:$/ { ac = 0 } ac && $1 == "sleep" { print $2; exit }')"
  if [ "$ac_sleep" = "0" ]; then
    ok "The Mac doesn't sleep on power"
  else
    bad "The Mac sleeps after ${ac_sleep:-?} minutes on power, so the vacuum drops out of Home. Fix: sudo pmset -c sleep 0"
  fi
else
  warn "Not macOS. These checks are written for a Mac."
fi

step "Node.js"
if load_nvm; then
  ok "nvm is installed"
  if resolve_toolchain "${HB_NODE_MAJOR:-$NODE_MAJOR_DEFAULT}"; then
    ok "Node.js for Homebridge: $NODE ($("$NODE" -v))"
  else
    bad "Node.js ${HB_NODE_MAJOR:-$NODE_MAJOR_DEFAULT} isn't installed with nvm. Fix: scripts/setup.sh"
  fi
  default_version="$(set +u; nvm version default 2>/dev/null || true)"
  if node_major_supported "$(node_major "${default_version:-none}")"; then
    ok "nvm default is $default_version"
  else
    warn "nvm default is ${default_version:-not set}. The plugin supports Node.js $NODE_MAJORS_SUPPORTED. Fix: nvm alias default 24"
  fi
else
  bad "nvm isn't installed or NVM_DIR points to the wrong folder. Check the NVM_DIR line in ~/.zshrc."
  NODE=""
fi
for other in $(other_nodes); do
  info "Another Node.js is installed at $other (often Homebrew). Fine, as long as the service runs on nvm's Node (checked below)."
done

step "Homebridge"
if [ -n "${NODE:-}" ]; then
  for pkg in homebridge homebridge-config-ui-x "$PLUGIN_NAME"; do
    pj="$NODE_BIN/../lib/node_modules/$pkg/package.json"
    if [ -f "$pj" ]; then
      v="$("$NODE" -p "require(process.argv[1]).version" "$pj" 2>/dev/null)"
      if [ "$pkg" = "homebridge" ] && ! version_ge "$v" "$HOMEBRIDGE_MIN_VERSION"; then
        bad "Homebridge $v is too old for Matter robot vacuums. Fix: scripts/setup.sh --upgrade"
      else
        ok "$pkg $v"
      fi
    else
      bad "$pkg isn't installed for $NODE. Fix: scripts/setup.sh"
    fi
  done
fi

service_node="$(service_node_path)"
if [ -z "$service_node" ]; then
  bad "The Homebridge service isn't installed. Fix: scripts/setup.sh"
else
  service_version="$("$service_node" -v 2>/dev/null || echo unknown)"
  if ! node_major_supported "$(node_major "$service_version")"; then
    bad "The service runs on Node.js $service_version ($service_node). The UI crashes with ERR_REQUIRE_ESM. Fix: scripts/hb.sh reinstall"
  elif [ -n "${NODE:-}" ] && [ "$service_node" != "$NODE" ]; then
    warn "The service runs on $service_node, not $NODE. Plugins installed with nvm's npm won't load. Fix: scripts/hb.sh reinstall"
  else
    ok "The service runs on $service_node ($service_version)"
  fi
fi

if command -v curl >/dev/null 2>&1; then
  code="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$HOMEBRIDGE_UI_URL" || true)"
  if [ "${code:-000}" != "000" ]; then
    ok "The Homebridge UI answers at $HOMEBRIDGE_UI_URL"
  else
    bad "The Homebridge UI doesn't answer at $HOMEBRIDGE_UI_URL. Check the log below."
  fi
fi

step "Your private details"
config="$HOMEBRIDGE_DIR/config.json"
if [ -f "$config" ]; then
  mode="$(file_mode "$config")"
  case "$mode" in
    600|400) ok "config.json is readable by your account only ($mode)" ;;
    *) warn "config.json ($mode) holds your MyDyson password in plain text and other accounts on this Mac can read it. Fix: scripts/hb.sh protect" ;;
  esac
  if grep -q "\"platform\"[[:space:]]*:[[:space:]]*\"[^\"]*[Dd]yson" "$config" 2>/dev/null \
     || grep -q "$PLUGIN_NAME" "$config" 2>/dev/null; then
    ok "config.json has a Dyson platform entry"
  else
    info "config.json has no Dyson entry yet. Sign in to MyDyson in the plugin's settings (docs/setup-guide.md, Step 4)."
  fi
else
  info "$config doesn't exist yet. Homebridge creates it on first start."
fi
if git -C "$HOMEBRIDGE_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  warn "$HOMEBRIDGE_DIR is inside a git repository. Don't commit or push it: it holds passwords, tokens and pairing codes."
fi

if [ "$READ_LOG" = "1" ]; then
  step "Homebridge log"
  if [ -r "$HOMEBRIDGE_LOG" ]; then
    "$BASH" "$SCRIPT_DIR/check-log.sh" "$HOMEBRIDGE_LOG" || problems=$((problems + 1))
  else
    info "No log at $HOMEBRIDGE_LOG yet."
  fi
fi

echo
if [ "$problems" -eq 0 ]; then
  printf '%sNo problems found.%s\n' "$C_GREEN" "$C_RESET"
else
  printf '%s%s problem(s) found. See the FAIL and ERROR lines above.%s\n' "$C_RED" "$problems" "$C_RESET"
fi
[ "$problems" -eq 0 ]
