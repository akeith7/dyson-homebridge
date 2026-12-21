#!/usr/bin/env bash
# Sets up Homebridge and homebridge-dyson-vis-nav on a Mac.
# Covers the terminal steps of the guide: prerequisites, Node.js, Homebridge
# as a service, and the plugin. Safe to run again: it skips what's done.
#
# Usage: scripts/setup.sh [options]
#   --node <22|24|26>     Node.js major version for Homebridge (default 24)
#   --upgrade             Reinstall Homebridge, the UI and the plugin at @latest
#   --fix-nvm-dir         Repair a stale NVM_DIR line in ~/.zshrc (backup kept)
#   --skip-sleep          Don't change the Mac's sleep setting
#   --skip-permissions    Don't restrict config.json to your account
#   --dry-run             Print the commands without running them
#   -h, --help            Show this help
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

NODE_MAJOR="$NODE_MAJOR_DEFAULT"
UPGRADE=0
FIX_NVM_DIR=0
SKIP_SLEEP=0
SKIP_PERMISSIONS=0
ZSHRC="${ZSHRC:-$HOME/.zshrc}"

usage() { print_help "${BASH_SOURCE[0]}"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --node) NODE_MAJOR="${2:-}"; shift ;;
    --upgrade) UPGRADE=1 ;;
    --fix-nvm-dir) FIX_NVM_DIR=1 ;;
    --skip-sleep) SKIP_SLEEP=1 ;;
    --skip-permissions) SKIP_PERMISSIONS=1 ;;
    --dry-run) DRY_RUN=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "Unknown option: $1" ;;
  esac
  shift
done

node_major_supported "$NODE_MAJOR" \
  || die "Node.js $NODE_MAJOR isn't supported by the plugin. Use one of: $NODE_MAJORS_SUPPORTED."

# ---------------------------------------------------------------------------
step "Checking this Mac"
# ---------------------------------------------------------------------------
if ! is_macos; then
  if [ "${SKIP_PLATFORM_CHECK:-0}" = "1" ]; then
    warn "Not macOS; continuing because SKIP_PLATFORM_CHECK=1."
  else
    die "This script is for macOS. On other systems, follow the Homebridge docs for your platform."
  fi
fi
[ "$(id -u)" -ne 0 ] || die "Run this as your normal user, not with sudo. It asks for your password when it needs it."
command -v sudo >/dev/null 2>&1 || die "sudo isn't available."
ok "Running as $(id -un)"
[ "$DRY_RUN" = "1" ] && info "Dry run: commands are printed, not run."

# ---------------------------------------------------------------------------
step "Step 1: Node.js $NODE_MAJOR with nvm"
# ---------------------------------------------------------------------------

# A leftover NVM_DIR line (often from an old Mac) makes nvm fail with
# "Permission denied" on a folder that doesn't exist.
if [ -f "$ZSHRC" ]; then
  stale_line="$(grep -E '^[[:space:]]*export[[:space:]]+NVM_DIR=' "$ZSHRC" | tail -n 1 || true)"
  if [ -n "$stale_line" ]; then
    stale_dir="$(printf '%s' "$stale_line" | sed -E 's/^[^=]*=//; s/^["'"'"']//; s/["'"'"']$//')"
    # Expand $HOME and ~ without eval.
    stale_dir="${stale_dir//\$HOME/$HOME}"; stale_dir="${stale_dir//\$\{HOME\}/$HOME}"
    case "$stale_dir" in "~"/*) stale_dir="$HOME/${stale_dir#\~/}" ;; esac
    if [ ! -d "$stale_dir" ]; then
      if [ "$FIX_NVM_DIR" = "1" ]; then
        backup="$ZSHRC.backup.$(date +%Y%m%d%H%M%S)"
        run cp "$ZSHRC" "$backup"
        if [ "$DRY_RUN" != "1" ]; then
          # shellcheck disable=SC2016  # write $HOME literally into .zshrc
          sed -E 's|^([[:space:]]*export[[:space:]]+NVM_DIR=).*$|\1"$HOME/.nvm"|' "$backup" > "$ZSHRC"
        fi
        ok "Set NVM_DIR to \"\$HOME/.nvm\" in $ZSHRC (backup: $backup). Open a new terminal afterwards."
        export NVM_DIR="$HOME/.nvm"
      else
        warn "$ZSHRC sets NVM_DIR to $stale_dir, which doesn't exist."
        warn "nvm will fail with \"Permission denied\". Rerun with --fix-nvm-dir, or set:"
        warn "  export NVM_DIR=\"\$HOME/.nvm\""
        export NVM_DIR="$HOME/.nvm"
      fi
    fi
  fi
fi

if ! load_nvm; then
  die "nvm isn't installed. Install it from https://github.com/nvm-sh/nvm#installing-and-updating, open a new terminal, then run this again."
fi
ok "nvm $(set +u; nvm --version 2>/dev/null || echo '?')"

if ! resolve_toolchain "$NODE_MAJOR"; then
  info "Node.js $NODE_MAJOR isn't installed yet."
  set +u; run nvm install "$NODE_MAJOR"; set -u
  if [ "$DRY_RUN" = "1" ]; then
    NODE="$NVM_DIR/versions/node/v$NODE_MAJOR/bin/node"
    NODE_BIN="$(dirname "$NODE")"; NPM="$NODE_BIN/npm"; HB="$NODE_BIN/hb-service"
  else
    resolve_toolchain "$NODE_MAJOR" || die "nvm couldn't install Node.js $NODE_MAJOR."
  fi
fi
ok "Node.js for Homebridge: $NODE"

# Make it the default if the current default isn't a supported version.
default_version="$(set +u; nvm version default 2>/dev/null || true)"
if ! node_major_supported "$(node_major "${default_version:-none}")"; then
  set +u; run nvm alias default "$NODE_MAJOR"; set -u
else
  ok "nvm default is $default_version"
fi

# Homebrew's Node can win under sudo. Everything below names nvm's Node
# explicitly, so this is a heads-up, not an error.
for other in $(other_nodes); do
  warn "Another Node.js is installed at $other (often Homebrew). That's fine: this script names nvm's Node for every step."
done

# Keep nvm's Node first, so npm's "#!/usr/bin/env node" finds the right one.
PATH="$NODE_BIN:$PATH"; export PATH

npm_() { run "$NODE" "$NPM" "$@"; }

pkg_version() {
  local pj="$NODE_BIN/../lib/node_modules/$1/package.json"
  [ -f "$pj" ] || return 0
  "$NODE" -p "require(process.argv[1]).version" "$pj" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
step "Step 2: Homebridge and its web UI, as a service"
# ---------------------------------------------------------------------------
hb_version="$(pkg_version homebridge)"
ui_version="$(pkg_version homebridge-config-ui-x)"
if [ "$UPGRADE" = "1" ] || [ -z "$hb_version" ] || [ -z "$ui_version" ] \
   || ! version_ge "$hb_version" "$HOMEBRIDGE_MIN_VERSION"; then
  npm_ install -g --unsafe-perm homebridge@latest homebridge-config-ui-x@latest
  hb_version="$(pkg_version homebridge)"
else
  ok "Homebridge $hb_version and Homebridge UI $ui_version are installed"
fi
if [ "$DRY_RUN" != "1" ] && ! version_ge "${hb_version:-0}" "$HOMEBRIDGE_MIN_VERSION"; then
  die "Homebridge ${hb_version:-(not installed)}: version $HOMEBRIDGE_MIN_VERSION or newer is needed for Matter robot vacuums."
fi

# Install the service with nvm's Node named explicitly. A plain
# `sudo hb-service install` can register Homebrew's Node instead.
service_node="$(service_node_path)"
SERVICE_CHANGED=0
if [ -z "$service_node" ]; then
  info "Installing the Homebridge service."
  run sudo "$NODE" "$HB" install
  SERVICE_CHANGED=1
elif [ "$service_node" != "$NODE" ]; then
  warn "The service runs on $service_node, not $NODE."
  info "Reinstalling it. Your settings in $HOMEBRIDGE_DIR are kept."
  run sudo "$NODE" "$HB" uninstall
  run sudo "$NODE" "$HB" install
  SERVICE_CHANGED=1
else
  ok "The Homebridge service runs on $NODE"
fi

# ---------------------------------------------------------------------------
step "Step 3: The $PLUGIN_NAME plugin"
# ---------------------------------------------------------------------------
# `hb-service add` answers "Plugin management is not supported on your
# platform" on macOS, so install with npm into the same Node.
plugin_version="$(pkg_version "$PLUGIN_NAME")"
PLUGIN_CHANGED=0
if [ "$UPGRADE" = "1" ] || [ -z "$plugin_version" ]; then
  npm_ install -g "${PLUGIN_NAME}@latest"
  PLUGIN_CHANGED=1
else
  ok "$PLUGIN_NAME $plugin_version is installed"
fi

# ---------------------------------------------------------------------------
step "Keeping the Mac awake on power"
# ---------------------------------------------------------------------------
if [ "$SKIP_SLEEP" = "1" ]; then
  info "Skipped. If the Mac sleeps, the vacuum drops out of Home."
else
  run sudo pmset -c sleep 0
fi

# ---------------------------------------------------------------------------
step "Protecting your MyDyson password"
# ---------------------------------------------------------------------------
# config.json holds your MyDyson email and password in plain text.
if [ "$SKIP_PERMISSIONS" = "1" ]; then
  info "Skipped."
elif [ -f "$HOMEBRIDGE_DIR/config.json" ]; then
  run chmod 600 "$HOMEBRIDGE_DIR/config.json"
  ok "Only your account can read $HOMEBRIDGE_DIR/config.json"
else
  info "$HOMEBRIDGE_DIR/config.json doesn't exist yet. After you sign in to MyDyson, run: scripts/hb.sh protect"
fi

# ---------------------------------------------------------------------------
step "Restarting Homebridge"
# ---------------------------------------------------------------------------
if [ "$PLUGIN_CHANGED" = "1" ] && [ "$SERVICE_CHANGED" = "0" ]; then
  run sudo "$NODE" "$HB" restart
else
  ok "Nothing to restart"
fi

cat <<EOF

${C_BOLD}Done with the terminal steps.${C_RESET}

Next, in the Homebridge UI at $HOMEBRIDGE_UI_URL:
  1. The first time, create an admin login.
  2. Plugins > $PLUGIN_NAME > Settings: sign in to MyDyson, request a code,
     enter the code Dyson emails you, and save.
  3. Plugin's ⋮ menu > Bridge Settings: turn on the child bridge and enable
     Matter for it (not for the main bridge). Save, then restart Homebridge.
  4. Run scripts/hb.sh protect, then scripts/doctor.sh.

Then add the vacuum in the Home app with its own code: scripts/hb.sh codes
Full steps: docs/setup-guide.md
EOF
