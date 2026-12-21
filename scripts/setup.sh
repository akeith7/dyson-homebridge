#!/usr/bin/env bash
# Sets up Matterbridge and matterbridge-dyson-robot on a Mac, so a Dyson
# Spot+Scrub Ai (or 360 Vis Nav) appears in Apple Home as a robot vacuum.
# Covers the terminal steps: Node.js, Matterbridge as a service, and the
# plugin. Safe to run again: it skips what's done.
#
# Usage: scripts/setup.sh [options]
#   --node <22|24|26>     Node.js major version (default 24)
#   --upgrade             Reinstall Matterbridge and the plugin at @latest
#   --fix-nvm-dir         Repair a stale NVM_DIR line in ~/.zshrc (backup kept)
#   --skip-sleep          Don't change the Mac's sleep setting
#   --skip-permissions    Don't restrict Matterbridge's data to your account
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
HOMEBRIDGE_PLIST="${HOMEBRIDGE_PLIST:-/Library/LaunchDaemons/com.homebridge.server.plist}"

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
NODE_MIN="$(node_min_for_major "$NODE_MAJOR")"

# ---------------------------------------------------------------------------
step "Checking this Mac"
# ---------------------------------------------------------------------------
if ! is_macos; then
  if [ "${SKIP_PLATFORM_CHECK:-0}" = "1" ]; then
    warn "Not macOS; continuing because SKIP_PLATFORM_CHECK=1."
  else
    die "This script is for macOS. On other systems, follow the Matterbridge docs for your platform."
  fi
fi
[ "$(id -u)" -ne 0 ] || die "Run this as your normal user, not with sudo. It asks for your password when it needs it."
command -v sudo >/dev/null 2>&1 || die "sudo isn't available."
ok "Running as $(id -un)"
[ "$DRY_RUN" = "1" ] && info "Dry run: commands are printed, not run."

# ---------------------------------------------------------------------------
step "Step 1: Node.js $NODE_MAJOR ($NODE_MIN or later) with nvm"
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
      else
        warn "$ZSHRC sets NVM_DIR to $stale_dir, which doesn't exist."
        warn "nvm will fail with \"Permission denied\". Rerun with --fix-nvm-dir, or set:"
        warn "  export NVM_DIR=\"\$HOME/.nvm\""
      fi
      export NVM_DIR="$HOME/.nvm"
    fi
  fi
fi

if ! load_nvm; then
  die "nvm isn't installed. Install it from https://github.com/nvm-sh/nvm#installing-and-updating, open a new terminal, then run this again."
fi
ok "nvm $(set +u; nvm --version 2>/dev/null || echo '?')"

if resolve_toolchain "$NODE_MAJOR" && node_version_ok "$("$NODE" -v)"; then
  ok "Node.js $("$NODE" -v): $NODE"
else
  if [ -n "${NODE:-}" ]; then
    info "Node.js $("$NODE" -v) is older than $NODE_MIN, which the plugin needs. Installing the latest $NODE_MAJOR."
  else
    info "Node.js $NODE_MAJOR isn't installed yet."
  fi
  set +u; run nvm install "$NODE_MAJOR"; set -u
  if [ "$DRY_RUN" = "1" ]; then
    NODE="$NVM_DIR/versions/node/v$NODE_MIN/bin/node"
    NODE_BIN="$(dirname "$NODE")"; NPM="$NODE_BIN/npm"; MB="$NODE_BIN/matterbridge"
  else
    resolve_toolchain "$NODE_MAJOR" || die "nvm couldn't install Node.js $NODE_MAJOR."
    node_version_ok "$("$NODE" -v)" || die "nvm installed Node.js $("$NODE" -v), but the plugin needs $NODE_MIN or later."
    ok "Node.js $("$NODE" -v): $NODE"
  fi
fi

# Make it the default if the current default isn't a supported version.
default_version="$(set +u; nvm version default 2>/dev/null || true)"
if node_version_ok "${default_version:-none}"; then
  ok "nvm default is $default_version"
else
  set +u; run nvm alias default "$NODE_MAJOR"; set -u
fi

# Another Node (Homebrew's, say) doesn't matter: every step below, and the
# service itself, names nvm's Node directly.
for other in $(other_nodes); do
  info "Another Node.js is installed at $other (often Homebrew). That's fine: this kit always names nvm's Node."
done

# Keep nvm's Node first, so npm's "#!/usr/bin/env node" finds the right one.
PATH="$NODE_BIN:$PATH"; export PATH
npm_() { run "$NODE" "$NPM" "$@"; }

# ---------------------------------------------------------------------------
step "Step 2: Matterbridge and the $PLUGIN_NAME plugin"
# ---------------------------------------------------------------------------
mb_version="$(pkg_version matterbridge)"
plugin_version="$(pkg_version "$PLUGIN_NAME")"
PLUGIN_CHANGED=0
if [ "$UPGRADE" = "1" ] || [ -z "$mb_version" ] || [ -z "$plugin_version" ] \
   || ! version_ge "$mb_version" "$MATTERBRIDGE_MIN_VERSION"; then
  npm_ install -g --omit=dev matterbridge@latest "${PLUGIN_NAME}@latest"
  if [ -z "$plugin_version" ] || [ "$UPGRADE" = "1" ]; then PLUGIN_CHANGED=1; fi
  mb_version="$(pkg_version matterbridge)"
  plugin_version="$(pkg_version "$PLUGIN_NAME")"
else
  ok "Matterbridge $mb_version and $PLUGIN_NAME $plugin_version are installed"
fi
if [ "$DRY_RUN" != "1" ] && ! version_ge "${mb_version:-0}" "$MATTERBRIDGE_MIN_VERSION"; then
  die "Matterbridge ${mb_version:-(not installed)}: version $MATTERBRIDGE_MIN_VERSION or later is needed."
fi

# ---------------------------------------------------------------------------
step "Step 3: Matterbridge as a service"
# ---------------------------------------------------------------------------
SERVICE_LOADED=1
[ -f "$LAUNCHD_PLIST" ] || SERVICE_LOADED=0

# A root-run install from Matterbridge's own docs uses the same label.
existing_user="$(plist_value UserName)"
if [ -f "$LAUNCHD_PLIST" ] && [ "$existing_user" != "$(id -un)" ]; then
  warn "$LAUNCHD_PLIST runs Matterbridge as ${existing_user:-root}. Replacing it with a job that runs as $(id -un)."
  warn "Settings from that install stay where they were and aren't moved."
fi

# Register the plugin with Matterbridge. `--add` registers and exits, so
# stop the service first to keep two copies from sharing the storage.
if [ "$PLUGIN_CHANGED" = "1" ]; then
  if [ "$SERVICE_LOADED" = "1" ]; then
    run sudo launchctl bootout "system/$LAUNCHD_LABEL" || true
    SERVICE_LOADED=0
  fi
  run "$NODE" "$MB" --homedir "$MB_HOME" --add "$PLUGIN_NAME"
fi

if service_up_to_date && [ "$SERVICE_LOADED" = "1" ]; then
  ok "The service runs Matterbridge on $NODE as $(id -un)"
elif service_up_to_date; then
  run sudo launchctl bootstrap system "$LAUNCHD_PLIST"
  run sudo launchctl enable "system/$LAUNCHD_LABEL"
else
  info "Installing the service: starts at boot, runs as $(id -un), uses $NODE."
  install_service
fi

if [ -f "$HOMEBRIDGE_PLIST" ]; then
  info "Homebridge is also installed. Its Vis Nav plugin can't control a Spot+Scrub."
  info "If you only used it for the robot, remove it: see \"Remove Homebridge\" in docs/setup-guide.md."
fi

# ---------------------------------------------------------------------------
step "Keeping the Mac awake on power"
# ---------------------------------------------------------------------------
if [ "$SKIP_SLEEP" = "1" ]; then
  info "Skipped. If the Mac sleeps, the robot drops out of Home."
else
  run sudo pmset -c sleep 0
fi

# ---------------------------------------------------------------------------
step "Protecting your MyDyson password and pairings"
# ---------------------------------------------------------------------------
if [ "$SKIP_PERMISSIONS" = "1" ]; then
  info "Skipped."
else
  protect_data
  info "After you sign in to MyDyson, run scripts/mb.sh protect once more."
fi

cat <<EOF

${C_BOLD}Done with the terminal steps.${C_RESET}

Next, in the Matterbridge UI at $MB_UI_URL (scripts/mb.sh ui):
  1. Open the $PLUGIN_NAME plugin config. Check that provisioningMethod is
     "Connect via AWS IoT gateway / Configure using MyDyson account".
  2. Enter your MyDyson email and password, click START AUTH, enter the code
     Dyson emails you, click SUBMIT CODE, then CONFIRM.
  3. Restart Matterbridge, then run: scripts/mb.sh protect

Then add the robot in the Home app with its own code: scripts/mb.sh codes
Check everything with: scripts/doctor.sh
Full steps: docs/setup-guide.md
EOF
