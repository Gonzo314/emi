#!/bin/sh
# Optional longer regression run. No app is opened or registered.
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d "$PWD/build-stress-XXXXXXXX")
case "$#" in
    0) set -- -O ;;
    1) [ "$1" = "--asan" ] || exit 2
       set -- -Onone -sanitize=address ;;
    *) exit 2 ;;
esac
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$dir/cache" "$@" \
    Sources/Monitor.swift Sources/Status.swift Sources/LinkReview.swift Sources/StartupPlist.swift \
    Sources/FirewallReview.swift Sources/VPNSignals.swift Sources/VPNRoutes.swift StressTests/main.swift -o "$dir/stress"
"$dir/stress"
