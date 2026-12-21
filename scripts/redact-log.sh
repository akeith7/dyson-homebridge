#!/usr/bin/env bash
# Removes your MyDyson token, pairing codes, serial numbers and other
# home-specific details from a Matterbridge log, so you can paste it into
# a bug report.
#
# Usage: scripts/redact-log.sh [log-file] > redacted.log
#        scripts/redact-log.sh < log-file
#
# The plugin logs your MyDyson token when you sign in, and Matterbridge
# prints Matter pairing codes. This hides those, plus serial numbers,
# email addresses, MAC-style IDs and setup URIs. Read the result before
# you share it: no pattern list catches everything.
set -euo pipefail

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  awk 'NR == 1 { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "${BASH_SOURCE[0]}"
  exit 0
fi

# Byte-wise matching keeps BSD sed (macOS) and GNU sed in step, and lets
# the QR-code block characters match as plain bytes.
export LC_ALL=C

FULL_BLOCK=$'\xe2\x96\x88'   # █
UPPER_HALF=$'\xe2\x96\x80'   # ▀
LOWER_HALF=$'\xe2\x96\x84'   # ▄

sed -E \
  -e $'s/\033\\[[0-9;]*m//g' \
  -e "s/.*(${FULL_BLOCK}|${UPPER_HALF}|${LOWER_HALF}).*/[QR code removed]/" \
  -e 's/(authorisation (complete|started):?[[:space:]]*).*/\1<redacted>/' \
  -e 's/MT:[A-Z0-9.-]+/MT:<redacted>/g' \
  -e 's/X-HM:\/\/[A-Za-z0-9]+/X-HM:\/\/<redacted>/g' \
  -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<email>/g' \
  -e 's/([Pp]asscode|[Dd]iscriminator|[Pp]in(code)?|[Ss]etup ?[Cc]ode|[Mm]anual ?[Cc]ode|[Pp]airing ?[Cc]ode)([^A-Za-z0-9]{1,4})[0-9][0-9 -]*[0-9]/\1\3<redacted>/g' \
  -e 's/([^0-9]|^)[0-9]{4}-[0-9]{3}-[0-9]{4}([^0-9]|$)/\1<pairing-code>\2/g' \
  -e 's/([^0-9]|^)[0-9]{3}-[0-9]{2}-[0-9]{3}([^0-9]|$)/\1<pin>\2/g' \
  -e 's/([^0-9]|^)([0-9]{11}|[0-9]{21})([^0-9]|$)/\1<pairing-code>\3/g' \
  -e 's/([Ss]erial( ?[Nn]umber)?|[Ss]erialNumber)([^A-Za-z0-9]{1,4})[A-Za-z0-9-]{6,}/\1\3<serial>/g' \
  -e 's/([^A-Z0-9]|^)[A-Z0-9]{3}-[A-Z]{2}-[A-Z0-9]{8}([^A-Z0-9]|$)/\1<serial>\2/g' \
  -e 's/([^0-9A-Fa-f:]|^)([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}([^0-9A-Fa-f:]|$)/\1<id>\3/g' \
  -e 's/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*/<token>/g' \
  "$@"
