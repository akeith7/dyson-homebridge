#!/usr/bin/env bash
# Reads the Matterbridge log and explains the messages that matter for a
# Dyson robot: what each one means and what to do.
#
# Usage: scripts/check-log.sh [options] [log-file ...]
#   --lines <n>   Read the last n lines of each file (default 5000)
#   --all         Read whole files
#   --all-runs    Include earlier Matterbridge runs (default: the latest run only)
#   -h, --help    Show this help
#
# Default log files: ~/Library/Logs/Matterbridge/matterbridge.log and .err
# Excerpts are passed through redact-log.sh, so they're safe to share.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

LINES_TO_READ=5000
ALL_RUNS=0
FILES=""

while [ $# -gt 0 ]; do
  case "$1" in
    --lines) LINES_TO_READ="${2:-}"; shift ;;
    --all) LINES_TO_READ=0 ;;
    --all-runs) ALL_RUNS=1 ;;
    -h|--help) print_help "${BASH_SOURCE[0]}"; exit 0 ;;
    -*) die "Unknown option: $1" ;;
    *) FILES="$FILES
$1" ;;
  esac
  shift
done
if [ -z "$FILES" ]; then
  FILES="
$MB_LOG
$MB_ERR"
fi

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
while IFS= read -r f; do
  [ -n "$f" ] || continue
  [ -r "$f" ] || continue
  if [ "$LINES_TO_READ" = "0" ]; then cat "$f"; else tail -n "$LINES_TO_READ" "$f"; fi
done <<EOF | sed -E $'s/\033\\[[0-9;?]*[A-Za-z]//g; s/[[:space:]]+$//' > "$TMP"
$FILES
EOF
if [ ! -s "$TMP" ]; then
  die "Nothing to read in:$(printf '%s' "$FILES" | tr '\n' ' '). Has Matterbridge started once?"
fi

# Matterbridge's own start lines. The plugin also logs "Starting
# matterbridge-dyson-robot: Matterbridge is starting", later in the same
# run, so the [Matterbridge] source is part of the match.
MB_START_RE='\[Matterbridge\] ?Matterbridge (is starting|started at)'

# Keep only the latest Matterbridge run, so messages that a restart has
# since resolved don't show up as current problems.
if [ "$ALL_RUNS" = "0" ]; then
  start_line="$(grep -nE "$MB_START_RE" "$TMP" | tail -n 1 | cut -d: -f1)"
  if [ -n "$start_line" ]; then
    # Include the "is starting" line just before "started at".
    [ "$start_line" -gt 1 ] && start_line=$((start_line - 1))
    tail -n +"$start_line" "$TMP" > "$TMP.run" && mv "$TMP.run" "$TMP"
  fi
fi

redact() { "$BASH" "$SCRIPT_DIR/redact-log.sh"; }

# level @@ pattern (ERE) @@ what it means @@ what to do
# Levels: error (needs action), action (a step for you), normal (expected,
# nothing to do), note (worth knowing).
KNOWN_MESSAGES='action@@dysonAccount is missing@@The plugin has no MyDyson account yet. Expected right after setup.@@In the plugin config, enter your MyDyson email and password and click START AUTH (docs/setup-guide.md, Step 4).
error@@is in error state@@A plugin failed to start, so Matterbridge holds back the whole bridge.@@Fix the error logged just before it (often the missing MyDyson sign-in), then restart Matterbridge.
action@@MyDyson account requires authorisation@@The plugin hasn'"'"'t signed in to MyDyson yet.@@In the plugin config, enter your MyDyson email and password and click START AUTH (docs/setup-guide.md, Step 4).
action@@containing an OTP code@@Dyson emailed you a sign-in code.@@Enter the code in the plugin config and click SUBMIT CODE, then CONFIRM.
action@@MyDyson account access authorised; Restart Matterbridge@@Sign-in worked.@@Restart Matterbridge (scripts/mb.sh restart), then run scripts/mb.sh protect.
error@@MyDyson account token expired@@The saved MyDyson sign-in no longer works.@@Sign in again in the plugin config: START AUTH, then the emailed code.
normal@@Too many requests@@Dyson'"'"'s servers are limiting sign-in attempts.@@Wait a few minutes before you try again.
error@@is not in MyDyson account@@A device in the plugin config isn'"'"'t in your MyDyson account.@@Add the robot in the MyDyson app, or remove the device from the plugin config.
note@@Spot\+Scrub Ai \(RB05\) is incomplete@@The plugin'"'"'s Spot+Scrub Ai support is experimental, built from another owner'"'"'s logs.@@Expected. Some warnings are normal. Report problems to matterbridge-dyson-robot with a redacted log.
error@@Unexpected structure of Dyson cloud API response|Failed to parse Dyson cloud API response@@Dyson'"'"'s cloud sent a reply the plugin doesn'"'"'t accept, so it can'"'"'t load your devices.@@See "Dyson cloud reply" below for which field it rejected.
note@@unrecognised by this plugin|Received unknown .*fault|Unexpected [^:]+: [A-Za-z]+ = '"'"'@@The robot sent something the plugin doesn'"'"'t recognize yet.@@Usually harmless with a Spot+Scrub. If something breaks, report it upstream with a redacted log.
action@@active fault@@The robot reported a fault, such as being stuck.@@Check the robot and the MyDyson app, fix the cause, and clear the error.
normal@@RVC map .* is out of date@@The robot hasn'"'"'t downloaded an edit you made in MyDyson.@@Nothing: it syncs by itself.
normal@@MQTT client reconnecting@@A short drop in the link to Dyson'"'"'s cloud.@@Nothing, if it doesn'"'"'t repeat for minutes on end.
error@@Port [0-9]+ is already in use|EADDRINUSE@@Another program is using a port Matterbridge needs.@@Quit the other program (an old Homebridge, or a second Matterbridge), then run scripts/mb.sh restart.
error@@Commissioning failed@@Pairing with a Matter controller failed.@@Remove the robot from Home, restart Matterbridge, and add it again with scripts/mb.sh codes.'

found_error=0
printf '%sKnown messages%s\n' "$C_BOLD" "$C_RESET"
matches=0
while IFS= read -r entry; do
  [ -n "$entry" ] || continue
  level="${entry%%@@*}"; rest="${entry#*@@}"
  pattern="${rest%%@@*}"; rest="${rest#*@@}"
  meaning="${rest%%@@*}"; action="${rest#*@@}"
  count="$(grep -Ec "$pattern" "$TMP" || true)"
  [ "$count" -gt 0 ] || continue
  matches=$((matches + 1))
  case "$level" in
    error)  label="${C_RED}ERROR ${C_RESET}"; found_error=1 ;;
    action) label="${C_YELLOW}ACTION${C_RESET}" ;;
    note)   label="${C_DIM}NOTE  ${C_RESET}" ;;
    *)      label="${C_GREEN}NORMAL${C_RESET}" ;;
  esac
  times="times"; [ "$count" -eq 1 ] && times="time"
  last="$(grep -E "$pattern" "$TMP" | tail -n 1 | redact | cut -c1-160)"
  printf '\n  %s  %s (seen %s %s)\n' "$label" "$meaning" "$count" "$times"
  printf '          Last: %s\n' "$last"
  printf '          Do:   %s\n' "$action"
done <<EOF
$KNOWN_MESSAGES
EOF
[ "$matches" -gt 0 ] || printf '  None of the known messages.\n'

if grep -qE 'Unexpected structure of Dyson cloud API response' "$TMP"; then
  printf '\n%sDyson cloud reply%s (fields only; the reply itself is left out)\n' "$C_BOLD" "$C_RESET"
  details="$(cloud_validation_lines "$TMP" | tail -n 12 | redact)"
  if [ -n "$details" ]; then
    printf '%s\n' "$details" | sed 's/^/    /'
  else
    info "No validation lines found. Check the Matterbridge log around the error."
  fi
  case "$details" in
    *capabilities*"not a valid enum value"*)
      printf '\n'
      info "Your Dyson's firmware reports a capability this plugin version doesn't know."
      info "Fix: scripts/allow-capability.sh --from-log, then report the names upstream"
      info "(docs/setup-guide.md, \"Report a problem\")." ;;
  esac
fi

printf '\n%sProgress%s\n' "$C_BOLD" "$C_RESET"
if grep -qE '\[Matterbridge\] ?Matterbridge started at' "$TMP"; then
  ok "Matterbridge started."
else
  warn "No \"Matterbridge started\" line. Check scripts/mb.sh status."
fi
selected="$(grep -E 'devices? in (MyDyson )?account, [0-9]+ devices? selected' "$TMP" | tail -n 1 | sed -E 's/.*[^0-9]([0-9]+ devices? in (MyDyson )?account)/\1/; s/:$//' || true)"
if [ -n "$selected" ]; then
  ok "MyDyson: $selected"
  # One row per device: model, product and status only. The serial number
  # and the name you gave the device are left out.
  devices="$(log_messages "$TMP" | awk '
    /devices? in (MyDyson )?account, [0-9]+ devices? selected/ { rows = ""; inlist = 1; next }
    inlist && /^    [^ ]/ {
      # The plugin prints a header row first.
      if ($0 ~ /Serial Number +Name +MQTT/) next
      n = split(substr($0, 5), f, /  +/)
      # Match the status anywhere in the row, so trailing control or
      # padding characters in the log cannot hide it.
      status = ($0 ~ /\(unsupported\)/) ? "(unsupported)" : (($0 ~ /Supported/) ? "Supported" : "unknown")
      if (n >= 5) rows = rows sprintf("%s|%s|%s\n", f[4], f[5], status)
      next
    }
    { inlist = 0 }
    END { printf "%s", rows }
  ')"
  while IFS='|' read -r model product status; do
    [ -n "$model" ] || continue
    case "$status" in
      Supported) ok "  $model $product: supported" ;;
      *)
        case "$model" in
          # Robot vacuums and air treatment families the plugin covers.
          RB*|TP*|HP*|PH*|BP*|DP*|AM*|HJ*)
            warn "  $model $product: not supported by $PLUGIN_NAME. Update it (scripts/setup.sh --upgrade); if it's still unsupported, report it upstream."
            found_error=1 ;;
          *)
            info "  $model $product: not a robot vacuum or air purifier, so it doesn't appear in Home. That's expected." ;;
        esac ;;
    esac
  done <<DEVICES
$devices
DEVICES
elif grep -qE 'Unexpected structure of Dyson cloud API response' "$TMP"; then
  warn "The plugin couldn't list your MyDyson devices: see \"Dyson cloud reply\" above."
else
  warn "The plugin hasn't listed your MyDyson devices yet. Sign in to MyDyson (docs/setup-guide.md, Step 4)."
fi
# Every robot node, with its latest pairing state, in the order they appear.
robots="$(grep -E 'Server node for .* is (not|already) commissioned' "$TMP" \
  | grep -Ev "Server node for (Matterbridge|$PLUGIN_NAME) is" \
  | awk '{
      name = $0; sub(/.*Server node for /, "", name); sub(/ is (not|already) commissioned.*/, "", name)
      if (!(name in state)) order[++n] = name
      state[name] = ($0 ~ /already commissioned/) ? "paired" : "open"
    }
    END { for (i = 1; i <= n; i++) print state[order[i]] "|" order[i] }' || true)"
if [ -z "$robots" ]; then
  info "No robot node yet. It appears once the plugin finds the robot in your MyDyson account."
fi
while IFS='|' read -r robot_state robot_name; do
  [ -n "$robot_name" ] || continue
  robot_name="$(printf '%s' "$robot_name" | redact)"
  if [ "$robot_state" = "paired" ]; then
    ok "Robot paired with Home: $robot_name"
  else
    ok "Robot ready to pair: $robot_name. Run scripts/mb.sh codes"
  fi
done <<ROBOTS
$robots
ROBOTS
# Air purifiers and other non-robot devices come through the main bridge.
air="$(printf '%s\n' "${devices:-}" | grep -Ev '^RB' | grep 'Supported$' || true)"
if [ -n "$air" ]; then
  bridge="$(grep -E 'Server node for Matterbridge is (not|already) commissioned' "$TMP" | tail -n 1 || true)"
  case "$bridge" in
    *"already commissioned"*) ok "The Matterbridge bridge, which carries your air purifier, is paired with Home." ;;
    *"not commissioned"*) ok "Your air purifier is ready: pair the Matterbridge bridge in Home. Run scripts/mb.sh codes --bridge" ;;
    *) info "Your air purifier appears through the Matterbridge bridge once Matterbridge starts it." ;;
  esac
fi
rooms="$(grep -E 'Service Area' "$TMP" | tail -n 1 | sed -E 's/.*(Service Area)/\1/' || true)"
[ -z "$rooms" ] || info "Last room command: $(printf '%s' "$rooms" | redact)"

exit "$found_error"
