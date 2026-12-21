# shellcheck shell=bash
# Shared helpers for the setup scripts. Source this file; don't run it.
# Written for the bash 3.2 that ships with macOS: no associative arrays,
# no mapfile, no ${var,,}.
# shellcheck disable=SC2034  # constants used by the scripts that source this

HOMEBRIDGE_DIR="${HOMEBRIDGE_DIR:-$HOME/.homebridge}"
HOMEBRIDGE_LOG="${HOMEBRIDGE_LOG:-$HOMEBRIDGE_DIR/homebridge.log}"
HOMEBRIDGE_UI_URL="${HOMEBRIDGE_UI_URL:-http://localhost:8581}"
PLUGIN_NAME="homebridge-dyson-vis-nav"
NODE_MAJOR_DEFAULT=24
NODE_MAJORS_SUPPORTED="22 24 26"
HOMEBRIDGE_MIN_VERSION="2.4.0"
# Where hb-service puts its launchd job on macOS.
LAUNCHD_PLIST="${LAUNCHD_PLIST:-/Library/LaunchDaemons/com.homebridge.server.plist}"

DRY_RUN="${DRY_RUN:-0}"

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_BOLD=$'\033[1m'; C_RED=$'\033[31m'; C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'; C_DIM=$'\033[2m'; C_RESET=$'\033[0m'
else
  C_BOLD=""; C_RED=""; C_GREEN=""; C_YELLOW=""; C_DIM=""; C_RESET=""
fi

step() { printf '\n%s==> %s%s\n' "$C_BOLD" "$*" "$C_RESET"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '    %sOK%s  %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '    %sWARN%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
fail() { printf '    %sFAIL%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die()  { fail "$*"; exit 1; }

# Print a command, then run it unless DRY_RUN=1.
run() {
  printf '    %s$ %s%s\n' "$C_DIM" "$*" "$C_RESET"
  if [ "$DRY_RUN" = "1" ]; then return 0; fi
  "$@"
}

# Print the comment block at the top of a script as its help text.
print_help() {
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$1"
}

# Paths of other node binaries on PATH that sudo could pick up, one per line.
other_nodes() {
  which -a node 2>/dev/null | grep -E '^(/opt/homebrew|/usr/local)/bin/node$' || true
}

is_macos() { [ "$(uname -s)" = "Darwin" ]; }

# Major version from a string such as "v24.11.0" or "24.11.0".
node_major() {
  local v="${1#v}"
  printf '%s\n' "${v%%.*}"
}

node_major_supported() {
  local major="$1" m
  for m in $NODE_MAJORS_SUPPORTED; do
    [ "$major" = "$m" ] && return 0
  done
  return 1
}

# True when version $1 >= version $2 (dotted numbers, pre-release suffix ignored).
version_ge() {
  local a="${1#v}" b="${2#v}" i ai bi
  a="${a%%-*}"; b="${b%%-*}"
  for i in 1 2 3; do
    ai="$(printf '%s' "$a" | cut -d. -f"$i")"; bi="$(printf '%s' "$b" | cut -d. -f"$i")"
    ai="${ai:-0}"; bi="${bi:-0}"
    if [ "$ai" -gt "$bi" ]; then return 0; fi
    if [ "$ai" -lt "$bi" ]; then return 1; fi
  done
  return 0
}

# Load nvm into this shell. Returns 1 when nvm isn't installed.
load_nvm() {
  if command -v nvm >/dev/null 2>&1; then return 0; fi
  export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
  # nvm.sh isn't safe under `set -u`.
  if [ -s "$NVM_DIR/nvm.sh" ]; then
    set +u
    # shellcheck disable=SC1091
    . "$NVM_DIR/nvm.sh"
    set -u
    return 0
  fi
  return 1
}

# Absolute path of nvm's node for a major version, or empty.
nvm_node_path() {
  local major="${1:-$NODE_MAJOR_DEFAULT}"
  set +u
  nvm which "$major" 2>/dev/null | tail -n 1
  set -u
}

# Paths to node, npm and hb-service that sit next to each other in one
# Node install, so sudo can't swap in Homebrew's Node.
resolve_toolchain() {
  NODE="$(nvm_node_path "${1:-$NODE_MAJOR_DEFAULT}")"
  if [ -z "$NODE" ] || [ ! -x "$NODE" ]; then
    NODE=""; NODE_BIN=""; NPM=""; HB=""
    return 1
  fi
  NODE_BIN="$(dirname "$NODE")"
  NPM="$NODE_BIN/npm"
  HB="$NODE_BIN/hb-service"
  export NODE NODE_BIN NPM HB
}

# The node binary the launchd job runs, read from its plist. Empty if none.
service_node_path() {
  [ -r "$LAUNCHD_PLIST" ] || return 0
  if command -v plutil >/dev/null 2>&1; then
    plutil -extract ProgramArguments.0 raw -o - "$LAUNCHD_PLIST" 2>/dev/null && return 0
  fi
  # Fallback: first <string> inside ProgramArguments.
  sed -n '/<key>ProgramArguments<\/key>/,/<\/array>/p' "$LAUNCHD_PLIST" \
    | sed -n 's:.*<string>\(.*\)</string>.*:\1:p' | head -n 1
}

# Homebridge version installed under the given npm, or empty.
installed_pkg_version() {
  local npm="$1" pkg="$2"
  "$npm" ls -g --depth=0 "$pkg" 2>/dev/null \
    | sed -n "s/.*${pkg}@\([0-9][0-9A-Za-z.+-]*\).*/\1/p" | head -n 1
}
