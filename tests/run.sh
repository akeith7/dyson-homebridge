#!/usr/bin/env bash
# Runs the script tests. Works on macOS (bash 3.2) and Linux.
# Usage: tests/run.sh   (or: /bin/bash tests/run.sh to test with macOS bash)
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIX="$ROOT/tests/fixtures"
export NO_COLOR=1

pass=0; failed=0
check() {
  local name="$1"; shift
  if "$@"; then pass=$((pass + 1)); printf 'ok    %s\n' "$name"
  else failed=$((failed + 1)); printf 'FAIL  %s\n' "$name"; fi
}
contains()     { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
not_contains() { ! contains "$1" "$2"; }

# --- lib/common.sh -----------------------------------------------------------
# shellcheck source=../scripts/lib/common.sh
. "$ROOT/scripts/lib/common.sh"
check "version_ge equal"           version_ge 2.4.0 2.4.0
check "version_ge newer minor"     version_ge 2.6.0 2.4.0
check "version_ge newer major"     version_ge 10.0.0 2.4.0
check "version_ge older"           eval '! version_ge 2.3.9 2.4.0'
check "version_ge v prefix"        version_ge v2.4.1 2.4.0
check "version_ge pre-release"     version_ge 2.4.0-beta.1 2.4.0
check "node_major"                 test "$(node_major v24.11.0)" = 24
check "node 24 supported"          node_major_supported 24
check "node 21 not supported"      eval '! node_major_supported 21'
check "node 23 not supported"      eval '! node_major_supported 23'
LAUNCHD_PLIST="$FIX/com.homebridge.server.plist"
check "service_node_path reads plist" \
  test "$(PATH=/usr/bin:/bin service_node_path)" = "/opt/homebrew/Cellar/node@21/21.7.3/bin/node"
LAUNCHD_PLIST="$FIX/missing.plist"
check "service_node_path empty when no plist" test -z "$(service_node_path)"

# --- redact-log.sh -----------------------------------------------------------
redacted="$("$BASH" "$ROOT/scripts/redact-log.sh" "$FIX/homebridge.log")"
for secret in 3497-011-2332 1111-222-3333 031-45-154 20202021 'MT:Y.K9042C00KA0648G00' \
              NK6-EU-MAA0717A someone@example.com 0E:4A:12:9B:77:C1 'X-HM://0024ABCDEFGHI' \
              'eyJhbGciOiJIUzI1NiJ9' '█'; do
  check "redact hides $secret" not_contains "$redacted" "$secret"
done
check "redact keeps timestamps"   contains "$redacted" "[12/20/2026, 10:44:30 AM]"
check "redact keeps messages"     contains "$redacted" "Stuck (65): Robot cannot recover from a drop"
check "redact keeps room summary" contains "$redacted" "Service Area: 1 map, 4 areas"
check "redact reads stdin"        contains "$("$BASH" "$ROOT/scripts/redact-log.sh" < "$FIX/homebridge.log")" "Manual Code: <redacted>"
check "redact plain 11 digits"    test "$(echo 'Manual pairing 34970112332 ok' | "$BASH" "$ROOT/scripts/redact-log.sh")" = "Manual pairing <pairing-code> ok"

# --- check-log.sh ------------------------------------------------------------
out="$("$BASH" "$ROOT/scripts/check-log.sh" "$FIX/homebridge.log")"; rc=$?
check "check-log healthy exit 0"        test "$rc" -eq 0
check "check-log finds stuck"           contains "$out" "A wheel went over an edge"
check "check-log finds resume"          contains "$out" "FullCleanCharging"
check "check-log finds vpn"             contains "$out" "VPN tunnel"
check "check-log finds bind tip"        contains "$out" "save CPU"
check "check-log sees plugin loaded"    contains "$out" "Homebridge loaded homebridge-dyson-vis-nav"
check "check-log sees matter vacuum"    contains "$out" "standalone Matter robot vacuum"
check "check-log lists rooms"           contains "$out" "Rooms sent to Home: 1 map, 4 areas"
check "check-log redacts excerpts"      not_contains "$out" "NK6-EU-MAA0717A"
check "check-log singular"              contains "$out" "(seen 1 time)"

out="$("$BASH" "$ROOT/scripts/check-log.sh" "$FIX/homebridge-esm.log" 2>&1)"; rc=$?
check "check-log ESM exit 1"            test "$rc" -eq 1
check "check-log ESM advice"            contains "$out" "scripts/hb.sh reinstall"
check "check-log ESM missing plugin"    contains "$out" 'No "Loaded plugin: homebridge-dyson-vis-nav"'

# --- hb.sh codes ---------------------------------------------------------------
out="$("$BASH" "$ROOT/scripts/hb.sh" codes "$FIX/homebridge.log")"
check "codes shows the vacuum code"     contains "$out" "3497-011-2332"
check "codes skips the bridge code"     not_contains "$out" "1111-222-3333"
check "codes fails without a vacuum"    eval "! \"\$BASH\" \"$ROOT/scripts/hb.sh\" codes \"$FIX/homebridge-esm.log\" >/dev/null 2>&1"

# --- setup.sh dry run with a fake nvm ------------------------------------------
TMPHOME="$(mktemp -d)"
trap 'rm -rf "$TMPHOME"' EXIT
mkdir -p "$TMPHOME/.nvm/versions/node/v24.11.0/bin" "$TMPHOME/.nvm/versions/node/v24.11.0/lib/node_modules"
FAKE_NODE="$TMPHOME/.nvm/versions/node/v24.11.0/bin/node"
printf '#!/bin/sh\necho v24.11.0\n' > "$FAKE_NODE"; chmod +x "$FAKE_NODE"
cat > "$TMPHOME/.nvm/nvm.sh" <<EOF
nvm() {
  case "\$1" in
    --version) echo 0.40.3 ;;
    which) echo "$FAKE_NODE" ;;
    version) echo "\${FAKE_DEFAULT:-N/A}" ;;
    *) echo "nvm \$*" ;;
  esac
}
EOF
printf 'export NVM_DIR="/Volumes/OldMac/.nvm"\n' > "$TMPHOME/.zshrc"

run_setup() {
  HOME="$TMPHOME" NVM_DIR="" ZSHRC="$TMPHOME/.zshrc" SKIP_PLATFORM_CHECK=1 \
  LAUNCHD_PLIST="$LAUNCHD_PLIST" PATH="/usr/bin:/bin" \
    "$BASH" "$ROOT/scripts/setup.sh" --dry-run "$@" 2>&1
}

if [ "$(id -u)" -eq 0 ]; then
  printf 'skip  setup.sh dry runs (they refuse to run as root)\n'
else
  LAUNCHD_PLIST="$FIX/missing.plist"
  out="$(run_setup)"; rc=$?
  check "setup dry run exits 0"              test "$rc" -eq 0
  check "setup warns about stale NVM_DIR"    contains "$out" "/Volumes/OldMac/.nvm, which doesn't exist"
  check "setup installs homebridge"          contains "$out" "$FAKE_NODE $TMPHOME/.nvm/versions/node/v24.11.0/bin/npm install -g --unsafe-perm homebridge@latest homebridge-config-ui-x@latest"
  check "setup names nvm node for service"   contains "$out" "sudo $FAKE_NODE $TMPHOME/.nvm/versions/node/v24.11.0/bin/hb-service install"
  check "setup installs plugin with npm"     contains "$out" "install -g homebridge-dyson-vis-nav@latest"
  check "setup keeps Mac awake"              contains "$out" "sudo pmset -c sleep 0"
  check "setup sets nvm default"             contains "$out" "nvm alias default 24"

  out="$(run_setup --skip-sleep)"
  check "setup --skip-sleep"                 not_contains "$out" "pmset"

  LAUNCHD_PLIST="$FIX/com.homebridge.server.plist"
  out="$(run_setup)"
  check "setup reinstalls service on wrong node" contains "$out" "hb-service uninstall"

  out="$(run_setup --fix-nvm-dir)"
  check "setup --fix-nvm-dir announces fix"  contains "$out" "Set NVM_DIR to"
  out="$(run_setup --node 21)"
  check "setup rejects node 21"              contains "$out" "isn't supported"
fi

printf '\n%s passed, %s failed\n' "$pass" "$failed"
[ "$failed" -eq 0 ]
