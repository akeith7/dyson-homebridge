# shellcheck shell=bash
# Shared helpers for the setup scripts. Source this file; don't run it.
# Written for the bash 3.2 that ships with macOS: no associative arrays,
# no mapfile, no ${var,,}.
# shellcheck disable=SC2034  # constants used by the scripts that source this

PLUGIN_NAME="matterbridge-dyson-robot"
MATTERBRIDGE_MIN_VERSION="3.11.2"   # matterbridge-dyson-robot's peer requirement
NODE_MAJOR_DEFAULT=24
NODE_MAJORS_SUPPORTED="22 24 26"
# Oldest release of each major that matterbridge-dyson-robot accepts.
NODE_MIN_22="22.23.2"
NODE_MIN_24="24.21.0"
NODE_MIN_26="26.10.0"

# Matterbridge keeps its data under this home: .matterbridge (settings,
# plugin configs, Matter pairings), .mattercert and Matterbridge (plugins).
MB_HOME="${MB_HOME:-$HOME}"
MB_DIR="${MB_DIR:-$MB_HOME/.matterbridge}"
MB_CERT_DIR="${MB_CERT_DIR:-$MB_HOME/.mattercert}"
MB_PLUGIN_CONFIG="${MB_PLUGIN_CONFIG:-$MB_DIR/$PLUGIN_NAME.config.json}"
MB_LOG_DIR="${MB_LOG_DIR:-$HOME/Library/Logs/Matterbridge}"
MB_LOG="${MB_LOG:-$MB_LOG_DIR/matterbridge.log}"
MB_ERR="${MB_ERR:-$MB_LOG_DIR/matterbridge.err}"
MB_UI_URL="${MB_UI_URL:-http://localhost:8283}"

# The launchd job. The label matches Matterbridge's own macOS docs, so
# their launchctl commands work too.
LAUNCHD_LABEL="matterbridge"
LAUNCHD_PLIST="${LAUNCHD_PLIST:-/Library/LaunchDaemons/matterbridge.plist}"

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

is_macos() { [ "$(uname -s)" = "Darwin" ]; }

# Paths of other node binaries on PATH, one per line.
other_nodes() {
  which -a node 2>/dev/null | grep -E '^(/opt/homebrew|/usr/local)/bin/node$' || true
}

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
    case "$ai$bi" in *[!0-9]*) return 1 ;; esac
    if [ "$ai" -gt "$bi" ]; then return 0; fi
    if [ "$ai" -lt "$bi" ]; then return 1; fi
  done
  return 0
}

# Oldest accepted release for a major version, or empty if unsupported.
node_min_for_major() {
  case "$1" in
    22) printf '%s\n' "$NODE_MIN_22" ;;
    24) printf '%s\n' "$NODE_MIN_24" ;;
    26) printf '%s\n' "$NODE_MIN_26" ;;
  esac
}

# True when a Node.js version ("v24.21.0") is new enough for the plugin.
node_version_ok() {
  local min
  min="$(node_min_for_major "$(node_major "$1")")"
  [ -n "$min" ] && version_ge "$1" "$min"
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

# Absolute path of nvm's newest node for a major version, or empty.
nvm_node_path() {
  local major="${1:-$NODE_MAJOR_DEFAULT}"
  set +u
  nvm which "$major" 2>/dev/null | tail -n 1
  set -u
}

# Set NODE, NODE_BIN, NPM and MB: node, npm and matterbridge from one
# Node install, so nothing can swap in Homebrew's Node.
resolve_toolchain() {
  NODE="$(nvm_node_path "${1:-$NODE_MAJOR_DEFAULT}")"
  if [ -z "$NODE" ] || [ ! -x "$NODE" ]; then
    NODE=""; NODE_BIN=""; NPM=""; MB=""
    return 1
  fi
  NODE_BIN="$(dirname "$NODE")"
  NPM="$NODE_BIN/npm"
  MB="$NODE_BIN/matterbridge"
  export NODE NODE_BIN NPM MB
}

# Version of a global package installed next to NODE, or empty.
pkg_version() {
  local pj="$NODE_BIN/../lib/node_modules/$1/package.json"
  [ -f "$pj" ] || return 0
  "$NODE" -p "require(process.argv[1]).version" "$pj" 2>/dev/null || true
}

# Value of a top-level <key> in the launchd plist (first <string> after it,
# or the first <string> of an array). Empty if missing.
plist_value() {
  local key="$1" file="${2:-$LAUNCHD_PLIST}"
  [ -r "$file" ] || return 0
  awk -v key="$key" '
    index($0, "<key>" key "</key>") { found = 1; next }
    found && /<string>/ {
      sub(/.*<string>/, ""); sub(/<\/string>.*/, ""); print; exit
    }
    found && /<key>/ { exit }
  ' "$file"
}

# The node binary the launchd job runs. Empty if there's no job.
service_node_path() { plist_value ProgramArguments; }

# Escape a string for an XML plist.
xml_escape() {
  printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

# Print the launchd job for Matterbridge. It starts at boot (no login
# needed), runs as you rather than root, and names nvm's Node directly.
render_plist() {
  local node="$1" mb="$2" user="$3" home="$4"
  local path_env log err
  path_env="$(dirname "$node"):/usr/bin:/bin:/usr/sbin:/sbin"
  node="$(xml_escape "$node")"; mb="$(xml_escape "$mb")"; user="$(xml_escape "$user")"
  home="$(xml_escape "$home")"; path_env="$(xml_escape "$path_env")"
  log="$(xml_escape "$MB_LOG")"; err="$(xml_escape "$MB_ERR")"
  cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LAUNCHD_LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>$node</string>
		<string>$mb</string>
		<string>--homedir</string>
		<string>$home</string>
		<string>--service</string>
		<string>--nosudo</string>
	</array>
	<key>UserName</key>
	<string>$user</string>
	<key>EnvironmentVariables</key>
	<dict>
		<key>PATH</key>
		<string>$path_env</string>
		<key>HOME</key>
		<string>$home</string>
	</dict>
	<key>WorkingDirectory</key>
	<string>$home</string>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>StandardOutPath</key>
	<string>$log</string>
	<key>StandardErrorPath</key>
	<string>$err</string>
</dict>
</plist>
EOF
}

# Write the launchd job and (re)load it. Needs NODE and MB set.
install_service() {
  local tmp
  tmp="$(mktemp)"
  render_plist "$NODE" "$MB" "$(id -un)" "$MB_HOME" > "$tmp"
  # The log files must exist and belong to you before launchd opens them.
  run mkdir -p "$MB_LOG_DIR"
  run touch "$MB_LOG" "$MB_ERR"
  if [ -f "$LAUNCHD_PLIST" ]; then
    run sudo launchctl bootout "system/$LAUNCHD_LABEL" || true
  fi
  run sudo install -m 644 -o root -g wheel "$tmp" "$LAUNCHD_PLIST"
  rm -f "$tmp"
  run sudo launchctl bootstrap system "$LAUNCHD_PLIST"
  run sudo launchctl enable "system/$LAUNCHD_LABEL"
}

# True when the launchd job on disk matches what install_service writes.
service_up_to_date() {
  [ -r "$LAUNCHD_PLIST" ] || return 1
  local tmp rc
  tmp="$(mktemp)"
  render_plist "$NODE" "$MB" "$(id -un)" "$MB_HOME" > "$tmp"
  cmp -s "$tmp" "$LAUNCHD_PLIST"; rc=$?
  rm -f "$tmp"
  return "$rc"
}

# Restrict Matterbridge's data to your account: it holds your MyDyson
# password and token, and the keys of your Matter pairings.
protect_data() {
  local d
  for d in "$MB_DIR" "$MB_CERT_DIR"; do
    if [ -d "$d" ]; then run chmod 700 "$d"; fi
  done
  if [ -f "$MB_PLUGIN_CONFIG" ]; then run chmod 600 "$MB_PLUGIN_CONFIG"; fi
  return 0
}

# Where matterbridge-dyson-robot is installed for NODE.
plugin_dir() {
  printf '%s\n' "${MB_PLUGIN_DIR:-$NODE_BIN/../lib/node_modules/$PLUGIN_NAME}"
}

# Strip terminal codes, trailing whitespace and the "[time] [source] "
# prefix from log lines.
log_messages() {
  sed -E $'s/\033\\[[0-9;?]*[A-Za-z]//g; s/[[:space:]]+$//; s/^\\[[^]]*\\] \\[[^]]*\\] ?//' "$@"
}

# The request and validation lines the plugin logs when a Dyson cloud reply
# doesn't match what it expects. They name fields, never values, so they're
# safe to share. The reply itself, logged after them, is left out: it can
# hold serial numbers and credentials.
cloud_validation_lines() {
  grep -hE '(GET|POST|PUT) /[^ ]*:|(├|└|│)─? ?(response|request)' "$@" 2>/dev/null || true
}

# Capability names in the device lists the plugin logged, one per line.
# Only quoted words inside "capabilities: [...]" are printed.
log_capabilities() {
  log_messages "$@" 2>/dev/null \
    | LC_ALL=C awk '/capabilities:/ {p=1; n=0} p {print; n++} p && (/\]/ || /null/ || n>30) {p=0}' \
    | grep -oE "'[A-Za-z0-9]+'" | tr -d "'" | sort -u || true
}

# Permission bits of a file, on macOS or Linux.
file_mode() {
  stat -f '%Lp' "$1" 2>/dev/null || stat -c '%a' "$1" 2>/dev/null
}
