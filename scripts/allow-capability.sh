#!/usr/bin/env bash
# Lets matterbridge-dyson-robot accept new Dyson firmware capabilities.
#
# When Dyson ships firmware with a capability the plugin doesn't know yet,
# the plugin rejects your whole MyDyson device list and the log shows
# "capabilities[n] is not a valid enum value". This adds the missing names
# to the installed plugin, backs up its files, and restarts Matterbridge.
# A plugin update replaces the patch; run this again if the update doesn't
# know the names yet.
#
# Usage: scripts/allow-capability.sh [options] [NAME ...]
#   --from-log     Find the unknown names in the Matterbridge log
#   --revert       Restore the plugin's original files
#   --no-restart   Don't restart Matterbridge afterwards
#   --dry-run      Show what would change, without changing it
#   -h, --help     Show this help
#
# Example: scripts/allow-capability.sh --from-log
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

FROM_LOG=0
REVERT=0
RESTART=1
NAMES=""

while [ $# -gt 0 ]; do
  case "$1" in
    --from-log) FROM_LOG=1 ;;
    --revert) REVERT=1 ;;
    --no-restart) RESTART=0 ;;
    --dry-run) DRY_RUN=1 ;;
    -h|--help) print_help "${BASH_SOURCE[0]}"; exit 0 ;;
    -*) die "Unknown option: $1" ;;
    *) NAMES="$NAMES $1" ;;
  esac
  shift
done

# Use nvm's Node, the one Matterbridge runs on.
if [ -z "${MB_PLUGIN_DIR:-}" ] || [ -z "${NODE:-}" ]; then
  load_nvm || die "nvm isn't installed. Run scripts/setup.sh first."
  resolve_toolchain "${MB_NODE_MAJOR:-$NODE_MAJOR_DEFAULT}" \
    || die "Node.js ${MB_NODE_MAJOR:-$NODE_MAJOR_DEFAULT} isn't installed with nvm. Run scripts/setup.sh first."
fi
PLUGIN="$(plugin_dir)"
[ -d "$PLUGIN" ] || die "$PLUGIN_NAME isn't installed at $PLUGIN. Run scripts/setup.sh first."
patcher() { "$NODE" "$SCRIPT_DIR/lib/capability-patch.mjs" "$PLUGIN" "$@"; }

restart() {
  if [ "$RESTART" = "1" ]; then
    run sudo launchctl kickstart -k "system/$LAUNCHD_LABEL"
  else
    info "Restart Matterbridge to apply this: scripts/mb.sh restart"
  fi
}

if [ "$REVERT" = "1" ]; then
  step "Restoring the plugin's original files"
  if [ "$DRY_RUN" = "1" ]; then
    info "Would restore any *.kit-backup files in $PLUGIN/dist."
    exit 0
  fi
  patcher revert
  restart
  exit 0
fi

if [ "$FROM_LOG" = "1" ]; then
  step "Reading capability names from the Matterbridge log"
  found="$(log_capabilities "$MB_LOG" "$MB_ERR" | tr '\n' ' ')"
  [ -n "${found// /}" ] || die "No capability lists in $MB_LOG. Sign in to MyDyson and restart Matterbridge first."
  NAMES="$NAMES $found"
fi
# shellcheck disable=SC2086  # NAMES is a space-separated list of plain words
set -- $NAMES
[ $# -gt 0 ] || die "Give capability names, or use --from-log. See --help."

plugin_version="$("$NODE" -p "require(process.argv[1]).version" "$PLUGIN/package.json" 2>/dev/null || echo '?')"
step "Checking which names $PLUGIN_NAME $plugin_version doesn't accept"
unknown="$(patcher unknown "$@" | tr '\n' ' ' | sed 's/ *$//')"
if [ -z "${unknown// /}" ]; then
  ok "The plugin already accepts all of them. Nothing to change."
  exit 0
fi
info "Not accepted yet: $unknown"

step "Adding them to the plugin"
if [ "$DRY_RUN" = "1" ]; then
  info "Dry run: would add $unknown to $PLUGIN/dist (originals backed up as *.kit-backup)."
  exit 0
fi
# shellcheck disable=SC2086
patcher add $unknown
ok "Backed up the originals as *.kit-backup. Undo with: scripts/allow-capability.sh --revert"
restart

cat <<EOF

${C_BOLD}Done.${C_RESET} After Matterbridge restarts, check the result: scripts/doctor.sh
A plugin update replaces this change. Run this script again after updating
if the plugin still doesn't know these names. Please report them upstream
so a release includes them: see "Report a problem" in docs/setup-guide.md.
EOF
