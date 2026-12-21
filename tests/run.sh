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

TMPHOME="$(mktemp -d)"
trap 'rm -rf "$TMPHOME"' EXIT

# --- lib/common.sh -----------------------------------------------------------
# shellcheck source=../scripts/lib/common.sh
. "$ROOT/scripts/lib/common.sh"
check "version_ge equal"           version_ge 3.11.2 3.11.2
check "version_ge newer patch"     version_ge 3.11.8 3.11.2
check "version_ge newer major"     version_ge 10.0.0 3.11.2
check "version_ge older"           eval '! version_ge 3.10.9 3.11.2'
check "version_ge v prefix"        version_ge v24.21.1 24.21.0
check "version_ge pre-release"     version_ge 3.11.2-dev.1 3.11.2
check "version_ge rejects junk"    eval '! version_ge N/A 22.0.0'
check "node_major"                 test "$(node_major v24.21.0)" = 24
check "node 24.21.0 ok"            node_version_ok v24.21.0
check "node 24.22.1 ok"            node_version_ok v24.22.1
check "node 24.11.0 too old"       eval '! node_version_ok v24.11.0'
check "node 22.23.2 ok"            node_version_ok v22.23.2
check "node 22.20.0 too old"       eval '! node_version_ok v22.20.0'
check "node 26.10.0 ok"            node_version_ok v26.10.0
check "node 23 unsupported"        eval '! node_version_ok v23.11.0'
check "node N/A unsupported"       eval '! node_version_ok N/A'
check "plist_value reads root plist" \
  test "$(plist_value ProgramArguments "$FIX/matterbridge-root.plist")" = "/usr/local/etc/matterbridge/.npm-global/bin/matterbridge"
check "plist_value empty UserName" test -z "$(plist_value UserName "$FIX/matterbridge-root.plist")"
check "plist_value missing file"   test -z "$(plist_value Label "$FIX/missing.plist")"

# render_plist: valid XML plist that runs nvm's node as the user.
MB_LOG="/Users/a&b/Library/Logs/Matterbridge/matterbridge.log"
rendered="$(render_plist "/Users/a&b/.nvm/versions/node/v24.21.0/bin/node" \
  "/Users/a&b/.nvm/versions/node/v24.21.0/bin/matterbridge" "alex" "/Users/a&b")"
MB_LOG="$TMPHOME/Library/Logs/Matterbridge/matterbridge.log"
printf '%s\n' "$rendered" > "$TMPHOME/rendered.plist"
check "plist escapes &"            contains "$rendered" "/Users/a&amp;b/.nvm"
check "plist runs as the user"     test "$(plist_value UserName "$TMPHOME/rendered.plist")" = "alex"
check "plist names nvm node first" test "$(plist_value ProgramArguments "$TMPHOME/rendered.plist")" = "/Users/a&amp;b/.nvm/versions/node/v24.21.0/bin/node"
check "plist uses --service"       contains "$rendered" "<string>--service</string>"
check "plist puts nvm on PATH"     contains "$rendered" "<string>/Users/a&amp;b/.nvm/versions/node/v24.21.0/bin:/usr/bin"
if command -v plutil >/dev/null 2>&1 && is_macos; then
  check "plist passes plutil -lint" plutil -lint -s "$TMPHOME/rendered.plist"
elif command -v python3 >/dev/null 2>&1; then
  check "plist parses as a plist" python3 -I -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1],"rb")); assert d["UserName"]=="alex" and d["ProgramArguments"][2]=="--homedir" and d["KeepAlive"] is True' "$TMPHOME/rendered.plist"
fi

# --- redact-log.sh -----------------------------------------------------------
redacted="$("$BASH" "$ROOT/scripts/redact-log.sh" "$FIX/matterbridge.log")"
for secret in AbCdEf123456SecretTokenValue 34970112332 11112223333 20202021 20242025 \
              'MT:Y.K9042C00KA0648G00' 'MT:-24J0AFN00KA0648G00' NK6-EU-MAA0717A someone@example.com; do
  check "redact hides $secret" not_contains "$redacted" "$secret"
done
check "redact keeps timestamps"   contains "$redacted" "[09:41:00.000]"
check "redact keeps messages"     contains "$redacted" "Support for Dyson Spot+Scrub Ai (RB05) is incomplete."
check "redact keeps node names"   contains "$redacted" "Server node for DysonSpot+ScrubAi is not commissioned"
check "redact strips colors"      not_contains "$redacted" $'\033'
auth_redacted="$("$BASH" "$ROOT/scripts/redact-log.sh" < "$FIX/matterbridge-auth.log")"
check "redact hides challenge id" not_contains "$auth_redacted" "0f1e2d3c-4b5a"
check "redact plain 11 digits"    test "$(echo 'code 34970112332 ok' | "$BASH" "$ROOT/scripts/redact-log.sh")" = "code <pairing-code> ok"
check "redact 4-3-4 code"         test "$(echo 'use 3497-011-2332 now' | "$BASH" "$ROOT/scripts/redact-log.sh")" = "use <pairing-code> now"
check "redact QR block art"       test "$(printf '\xe2\x96\x88\xe2\x96\x80\xe2\x96\x84 qr\n' | "$BASH" "$ROOT/scripts/redact-log.sh")" = "[QR code removed]"

# --- check-log.sh ------------------------------------------------------------
out="$("$BASH" "$ROOT/scripts/check-log.sh" "$FIX/matterbridge.log")"; rc=$?
check "check-log healthy exit 0"        test "$rc" -eq 0
check "check-log notes experimental"    contains "$out" "Spot+Scrub Ai support is experimental"
check "check-log notes unrecognised"    contains "$out" "doesn't recognize yet"
check "check-log finds fault"           contains "$out" "reported a fault"
check "check-log finds map sync"        contains "$out" "hasn't downloaded an edit"
check "check-log finds reconnect"       contains "$out" "short drop in the link"
check "check-log started"               contains "$out" "Matterbridge started."
check "check-log device count"          contains "$out" "MyDyson: 1 device in MyDyson account, 1 device selected"
check "check-log robot ready"           contains "$out" "ready to pair: DysonSpot+ScrubAi"
check "check-log skips main bridge"     not_contains "$out" "ready to pair: Matterbridge"
check "check-log redacts excerpts"      not_contains "$out" "NK6-EU-MAA0717A"
check "check-log singular"              contains "$out" "(seen 1 time)"

out="$("$BASH" "$ROOT/scripts/check-log.sh" "$FIX/matterbridge-auth.log" 2>&1)"; rc=$?
check "check-log auth exit 1 (port)"    test "$rc" -eq 1
check "check-log asks to sign in"       contains "$out" "START AUTH"
check "check-log asks for the code"     contains "$out" "SUBMIT CODE"
check "check-log port in use"           contains "$out" "using a port Matterbridge needs"
check "check-log no devices yet"        contains "$out" "hasn't listed your MyDyson devices"

out="$("$BASH" "$ROOT/scripts/check-log.sh" "$FIX/matterbridge-noconfig.log" 2>&1)"; rc=$?
check "check-log no-config exit 1"      test "$rc" -eq 1
check "check-log explains no account"   contains "$out" "has no MyDyson account yet"
check "check-log explains error state"  contains "$out" "holds back the whole bridge"
check "check-log points to START AUTH"  contains "$out" "click START AUTH"

out="$("$BASH" "$ROOT/scripts/check-log.sh" "$FIX/matterbridge-paired.log")"
check "check-log robot paired"          contains "$out" "paired with Home: DysonSpot+ScrubAi"
sensitive="$TMPHOME/matterbridge-sensitive.log"
printf '%s\n' \
  'Matterbridge is starting' \
  '[10:00:02.100] [Matterbridge] Server node for Private Robot someone@example.com NK6-EU-MAA0717A is not commissioned.' \
  '[10:00:03.100] [Dyson Robot] Service Area command: SelectAreas someone@example.com 1, 3' > "$sensitive"
out="$("$BASH" "$ROOT/scripts/check-log.sh" "$sensitive" 2>&1)"
check "check-log redacts robot email"   not_contains "$out" "someone@example.com"
check "check-log redacts robot serial"  not_contains "$out" "NK6-EU-MAA0717A"
check "check-log redacts room email"    not_contains "$out" "someone@example.com"
out="$("$BASH" "$ROOT/scripts/check-log.sh" "$FIX/matterbridge.log" "$FIX/matterbridge-auth.log" 2>&1)"
check "check-log reads several files"   contains "$out" "START AUTH"
check "check-log missing file fails"    eval "! \"\$BASH\" \"$ROOT/scripts/check-log.sh\" \"$FIX/missing.log\" >/dev/null 2>&1"

# --- mb.sh codes ---------------------------------------------------------------
out="$("$BASH" "$ROOT/scripts/mb.sh" codes "$FIX/matterbridge.log")"
check "codes shows the robot code"      contains "$out" "Manual code:  3497-011-2332"
check "codes names the robot"           contains "$out" "Robot:        DysonSpot+ScrubAi"
check "codes shows the QR link"         contains "$out" "data=MT:Y.K9042C00KA0648G00"
check "codes skips the bridge code"     not_contains "$out" "1111"
out="$("$BASH" "$ROOT/scripts/mb.sh" codes "$FIX/matterbridge-paired.log")"
check "codes says already paired"       contains "$out" "already paired"
check "codes fails without a robot"     eval "! \"\$BASH\" \"$ROOT/scripts/mb.sh\" codes \"$FIX/matterbridge-auth.log\" >/dev/null 2>&1"

# --- air purifiers -------------------------------------------------------------
PUR="$FIX/matterbridge-purifier.log"
out="$("$BASH" "$ROOT/scripts/check-log.sh" "$PUR" 2>&1)"
check "devices: lists the robot"        contains "$out" "RB05-AA Dyson Spot+Scrub™ Ai: supported"
check "devices: lists a second robot"   contains "$out" "RB03 Dyson 360 Vis Nav™: supported"
check "devices: lists the purifier"     contains "$out" "PH04 Dyson Purifier Humidify + Cool™ Formaldehyde: supported"
check "devices: skip the header row"    not_contains "$out" "Model Product Name"
check "devices: other products expected" contains "$out" "SV47-AA Dyson V15 Detect™: not a robot vacuum or air purifier"
check "devices: WashG1 expected"        contains "$out" "WR01-AA Dyson WashG1™: not a robot vacuum or air purifier"
check "devices: no error for those"     not_contains "$out" "ERROR"
check "devices: omit device names"      not_contains "$out" '"Upstairs"'
check "devices: count has no colon"     contains "$out" "3 devices selected"$'\n'
check "devices: Matterbridge started"   contains "$out" "Matterbridge started."
check "robots: first is paired"         contains "$out" "Robot paired with Home: Upstairs"
check "robots: second ready to pair"    contains "$out" "Robot ready to pair: Downstairs"
"$BASH" "$ROOT/scripts/check-log.sh" "$PUR" >/dev/null 2>&1; rc=$?
check "devices: healthy account exit 0" test "$rc" -eq 0
sed 's/SV47-AA/HJ10   /' "$PUR" > "$TMPHOME/hushjet.log"
out="$("$BASH" "$ROOT/scripts/check-log.sh" "$TMPHOME/hushjet.log" 2>&1)"; rc=$?
check "devices: flags unsupported purifier" contains "$out" "HJ10 Dyson V15 Detect™: not supported by"
check "devices: unsupported purifier exit 1" test "$rc" -eq 1
check "devices: omit serials"           not_contains "$out" "P9X-US-RHA1234A"
check "devices: point to bridge code"   contains "$out" "scripts/mb.sh codes --bridge"
# Stray control characters at line ends must not hide a device's status.
sed $'s/$/\033[K\r/' "$PUR" > "$TMPHOME/junk.log"
out="$("$BASH" "$ROOT/scripts/check-log.sh" "$TMPHOME/junk.log" 2>&1)"
check "devices: robust to line junk"    contains "$out" "PH04 Dyson Purifier Humidify + Cool™ Formaldehyde: supported"
check "devices: robot robust to junk"   contains "$out" "RB05-AA Dyson Spot+Scrub™ Ai: supported"
out="$("$BASH" "$ROOT/scripts/check-log.sh" "$FIX/matterbridge.log" 2>&1)"
check "devices: no purifier, no bridge" not_contains "$out" "codes --bridge"
out="$("$BASH" "$ROOT/scripts/mb.sh" codes --bridge "$PUR")"
check "codes --bridge shows bridge"     contains "$out" "Bridge:       Matterbridge"
check "codes --bridge shows its code"   contains "$out" "Manual code:  1111-222-3333"
check "codes --bridge explains why"     contains "$out" "air purifier"
out="$("$BASH" "$ROOT/scripts/mb.sh" codes "$PUR")"
check "codes robot still paired"        contains "$out" "Upstairs is already paired"
check "codes second robot's code"       contains "$out" "Manual code:  3497-011-2332"
check "codes names the second robot"    contains "$out" "Robot:        Downstairs"
check "codes robot skips bridge"        not_contains "$out" "1111"

# --- Dyson cloud reply errors ------------------------------------------------
CLOUD="$FIX/matterbridge-cloud-error.log"
caps="$(log_capabilities "$CLOUD")"
check "capabilities found in log"       contains "$caps" "AllAreasClean"
check "capabilities include DeleteRoom" contains "$caps" "DeleteRoom"
for secret in NK6-EU-MAA0717A QWxhZGRpbjpvcGVuc2VzYW1l RB05PR; do
  check "capabilities omit $secret"     not_contains "$caps" "$secret"
done
vlines="$(cloud_validation_lines "$CLOUD")"
check "validation lines name the field" contains "$vlines" "capabilities[12] is not a valid enum value"
check "validation lines name the call"  contains "$vlines" "GET /v3/manifest:"
check "validation lines omit the reply" not_contains "$vlines" "QWxhZGRpbjpvcGVuc2VzYW1l"
check "validation lines skip config"    not_contains "$vlines" "PLATFORM_CONFIG"

out="$("$BASH" "$ROOT/scripts/check-log.sh" "$CLOUD" 2>&1)"; rc=$?
check "check-log cloud error exit 1"    test "$rc" -eq 1
check "check-log flags the cloud error" contains "$out" "reply the plugin doesn't accept"
check "check-log shows the field"       contains "$out" "capabilities[12] is not a valid enum value"
check "check-log suggests the fix"      contains "$out" "scripts/allow-capability.sh --from-log"
check "check-log omits the reply"       not_contains "$out" "QWxhZGRpbjpvcGVuc2VzYW1l"
check "check-log omits the serial"      not_contains "$out" "NK6-EU-MAA0717A"
check "check-log not a harmless note"   not_contains "$out" "doesn't recognize yet"
check "check-log progress points to it" contains "$out" "couldn't list your MyDyson devices"
check "check-log reads the latest run"  not_contains "$out" "has no MyDyson account yet"
out="$("$BASH" "$ROOT/scripts/check-log.sh" --all-runs "$CLOUD" 2>&1)"
check "check-log --all-runs sees older" contains "$out" "has no MyDyson account yet"

# --- capability patch (needs Node.js) -----------------------------------------
if command -v node >/dev/null 2>&1; then
  PATCHER="$ROOT/scripts/lib/capability-patch.mjs"
  cp -R "$FIX/fake-plugin" "$TMPHOME/plugin"
  P="$TMPHOME/plugin"
  check "patch: lists unknown names"    test "$(node "$PATCHER" "$P" unknown Mapping DeleteRoom AllAreasClean | tr '\n' ' ')" = "DeleteRoom AllAreasClean "
  check "patch: rejects bad names"      eval "! node \"$PATCHER\" \"$P\" add 'bad name' >/dev/null 2>&1"
  node "$PATCHER" "$P" add DeleteRoom AllAreasClean >/dev/null
  check "patch: checker accepts new"    contains "$(cat "$P/dist/ti/dyson-cloud-types-ti.js")" '    "DeleteRoom": "DeleteRoom",'
  check "patch: enum accepts new"       contains "$(cat "$P/dist/dyson-cloud-types.js")" '    DysonManifestCapability["DeleteRoom"] = "DeleteRoom";'
  check "patch: keeps old entries"      contains "$(cat "$P/dist/ti/dyson-cloud-types-ti.js")" '"SelfCleanV2": "SelfCleanV2",'
  check "patch: block still closes"     contains "$(cat "$P/dist/ti/dyson-cloud-types-ti.js")" $'"AllAreasClean": "AllAreasClean",\n});'
  check "patch: nothing left unknown"   test -z "$(node "$PATCHER" "$P" unknown DeleteRoom AllAreasClean)"
  check "patch: backups made"           test -f "$P/dist/ti/dyson-cloud-types-ti.js.kit-backup"
  node "$PATCHER" "$P" add DeleteRoom >/dev/null
  check "patch: second add is a no-op"  test "$(grep -c DeleteRoom "$P/dist/ti/dyson-cloud-types-ti.js")" -eq 1
  node "$PATCHER" "$P" revert >/dev/null
  check "patch: revert restores"        cmp -s "$FIX/fake-plugin/dist/ti/dyson-cloud-types-ti.js" "$P/dist/ti/dyson-cloud-types-ti.js"
  check "patch: revert restores enum"   cmp -s "$FIX/fake-plugin/dist/dyson-cloud-types.js" "$P/dist/dyson-cloud-types.js"
  printf 'export const Other = 1;\n' > "$P/dist/dyson-cloud-types.js"
  check "patch: refuses unknown layout" eval "! node \"$PATCHER\" \"$P\" add DeleteRoom >/dev/null 2>&1"
  check "patch: left checker untouched" cmp -s "$FIX/fake-plugin/dist/ti/dyson-cloud-types-ti.js" "$P/dist/ti/dyson-cloud-types-ti.js"
  rm -rf "$P"

  cp -R "$FIX/fake-plugin" "$TMPHOME/plugin"
  allow() {
    MB_PLUGIN_DIR="$P" NODE="$(command -v node)" MB_LOG="${ALLOW_LOG:-$CLOUD}" MB_ERR="$FIX/missing.log" \
      "$BASH" "$ROOT/scripts/allow-capability.sh" --no-restart "$@" 2>&1
  }
  out="$(allow --from-log --dry-run)"
  check "allow: dry run lists names"    contains "$out" "would add AllAreasClean AllAreasCleanSettings"
  check "allow: dry run changes nothing" cmp -s "$FIX/fake-plugin/dist/ti/dyson-cloud-types-ti.js" "$P/dist/ti/dyson-cloud-types-ti.js"
  out="$(allow --from-log)"
  check "allow: adds from the log"      contains "$out" "added AllAreasClean, AllAreasCleanSettings"
  check "allow: says how to restart"    contains "$out" "scripts/mb.sh restart"
  out="$(allow --from-log)"
  check "allow: rerun changes nothing"  contains "$out" "already accepts all of them"
  out="$(allow --revert)"
  check "allow: revert restores"        cmp -s "$FIX/fake-plugin/dist/ti/dyson-cloud-types-ti.js" "$P/dist/ti/dyson-cloud-types-ti.js"
  out="$(ALLOW_LOG="$FIX/matterbridge-auth.log" allow --from-log)"
  check "allow: no lists in log fails"  contains "$out" "No capability lists"
  rm -rf "$P"
else
  printf 'skip  capability patch tests (Node.js not installed)\n'
fi

# --- setup.sh dry run with a fake nvm ------------------------------------------
make_fake_nvm() {  # $1 = node version the fake nvm reports
  rm -rf "$TMPHOME/.nvm"
  local bin="$TMPHOME/.nvm/versions/node/$1/bin"
  mkdir -p "$bin" "$TMPHOME/.nvm/versions/node/$1/lib/node_modules"
  FAKE_NODE="$bin/node"
  printf '#!/bin/sh\necho %s\n' "$1" > "$FAKE_NODE"; chmod +x "$FAKE_NODE"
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
}
printf 'export NVM_DIR="/Volumes/OldMac/.nvm"\n' > "$TMPHOME/.zshrc"

run_setup() {
  HOME="$TMPHOME" NVM_DIR="" ZSHRC="$TMPHOME/.zshrc" SKIP_PLATFORM_CHECK=1 \
  LAUNCHD_PLIST="$PLIST" HOMEBRIDGE_PLIST="${HB_PLIST:-$FIX/missing.plist}" PATH="/usr/bin:/bin" \
    "$BASH" "$ROOT/scripts/setup.sh" --dry-run "$@" 2>&1
}

if [ "$(id -u)" -eq 0 ]; then
  printf 'skip  setup.sh dry runs (they refuse to run as root)\n'
else
  make_fake_nvm v24.21.0
  BIN="$TMPHOME/.nvm/versions/node/v24.21.0/bin"
  PLIST="$FIX/missing.plist"
  out="$(run_setup)"; rc=$?
  check "setup dry run exits 0"              test "$rc" -eq 0
  check "setup warns about stale NVM_DIR"    contains "$out" "/Volumes/OldMac/.nvm, which doesn't exist"
  check "setup keeps a new enough node"      not_contains "$out" "nvm install"
  check "setup installs matterbridge"        contains "$out" "$FAKE_NODE $BIN/npm install -g --omit=dev matterbridge@latest matterbridge-dyson-robot@latest"
  check "setup registers the plugin"         contains "$out" "$FAKE_NODE $BIN/matterbridge --homedir $TMPHOME --add matterbridge-dyson-robot"
  check "setup installs the launchd job"     contains "$out" "sudo install -m 644 -o root -g wheel"
  check "setup loads the launchd job"        contains "$out" "sudo launchctl bootstrap system $FIX/missing.plist"
  check "setup keeps Mac awake"              contains "$out" "sudo pmset -c sleep 0"
  check "setup sets nvm default"             contains "$out" "nvm alias default 24"
  check "setup prints next steps"            contains "$out" "START AUTH"

  out="$(run_setup --skip-sleep)"
  check "setup --skip-sleep"                 not_contains "$out" "pmset"

  PLIST="$FIX/matterbridge-root.plist"
  out="$(run_setup)"
  check "setup replaces a root-run job"      contains "$out" "runs Matterbridge as root. Replacing it"
  check "setup stops the old job first"      contains "$out" "sudo launchctl bootout system/matterbridge"

  PLIST="$FIX/missing.plist"
  HB_PLIST="$FIX/matterbridge-root.plist"
  out="$(run_setup)"
  check "setup mentions old Homebridge"      contains "$out" "Homebridge is also installed"
  unset HB_PLIST

  make_fake_nvm v24.11.0
  out="$(run_setup)"
  check "setup upgrades a too-old node"      contains "$out" "older than 24.21.0"
  check "setup runs nvm install 24"          contains "$out" "nvm install 24"

  out="$(run_setup --fix-nvm-dir)"
  check "setup --fix-nvm-dir announces fix"  contains "$out" "Set NVM_DIR to"
  out="$(run_setup --node 21)"
  check "setup rejects node 21"              contains "$out" "isn't supported"
fi

printf '\n%s passed, %s failed\n' "$pass" "$failed"
[ "$failed" -eq 0 ]
