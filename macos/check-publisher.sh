#!/bin/sh
# Offline diagnostic for direct distribution. The local ad-hoc app MUST fail.
# Supply the expected bundle ID and team via an independent trusted channel.
set -eu
export LC_ALL=C
[ "$#" -eq 3 ] || { echo "Usage: check-publisher.sh <app> <expected-id> <expected-team>" >&2; exit 2; }
app="$1"
identifier="$2"
team="$3"
case "$app" in -*) exit 2 ;; esac
case "$identifier" in ''|*[!A-Za-z0-9.-]*) exit 2 ;; esac
case "$team" in *[!A-Z0-9]*) exit 2 ;; esac
[ "${#team}" -eq 10 ] || exit 2
[ -d "$app" ] && [ ! -L "$app" ] || exit 2
rule="anchor apple generic and identifier \"$identifier\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"$team\""
/usr/bin/codesign --verify --strict --verbose=2 -R="$rule" "$app"
/usr/bin/codesign -d --verbose=4 "$app" 2>&1 | /usr/bin/grep -q 'flags=.*runtime'
echo "Expected Developer ID and runtime verified. Notarization, provenance and release readiness require separate checks."
