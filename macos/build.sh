#!/bin/sh
set -eu
cd "$(dirname "$0")"
# Normal builds require positive Apple trust. Restricted local tests may instead
# exercise the fail-closed path after the OS itself rejects the control file.
trust_test=normal
if [ "$#" -gt 0 ]; then
    [ "$#" -eq 1 ] && [ "$1" = "--test-unavailable-trust" ] || exit 2
    if control=$(/usr/bin/codesign --verify --strict /usr/bin/true 2>&1); then exit 2; fi
    case "$control" in
        *CSSMERR_TP_NOT_TRUSTED*) trust_test=unavailable ;;
        *) echo "Unexpected trust failure. Stopping." >&2; exit 1 ;;
    esac
    echo "Restricted local test. Positive Apple trust is untested. Checking refusal instead."
fi
/bin/sh test-privacy.sh
dir=$(mktemp -d "$PWD/build-XXXXXXXX")
echo "Building in $dir"
cp -R Sources Tests Events StatusTests InteractionTests Icon VisualTests PanelTests LinkTests ReviewTests MemoryTests NetworkTests PathTests ResourceTests PrivacyTests InstanceTests StartupTests check-privacy.sh Info.plist "$dir/"
cd "$dir"
mkdir -p swift-cache
xcrun swiftc -swift-version 5 -module-cache-path "$PWD/swift-cache" Sources/Artwork.swift Icon/main.swift -o draw-icon
./draw-icon
xcrun swiftc -swift-version 5 -module-cache-path "$PWD/swift-cache" Sources/Monitor.swift Sources/Status.swift Sources/Artwork.swift Sources/TrayMark.swift VisualTests/main.swift -o render-marks
./render-marks
xcrun swiftc -swift-version 5 -O -module-cache-path "$PWD/swift-cache" Sources/Monitor.swift Tests/main.swift -o test-core
./test-core
xcrun swiftc -swift-version 5 -O -module-cache-path "$PWD/swift-cache" Sources/Monitor.swift Sources/Status.swift StatusTests/main.swift -o test-status
./test-status
xcrun swiftc -swift-version 5 -O -module-cache-path "$PWD/swift-cache" Sources/Monitor.swift Sources/Status.swift Sources/Monitoring.swift Sources/Watcher.swift Events/main.swift -o test-events
./test-events
xcrun swiftc -swift-version 5 -O -module-cache-path "$PWD/swift-cache" Sources/Interaction.swift InteractionTests/main.swift -o test-interaction
./test-interaction
for suite in PanelTests ReviewTests; do
    xcrun swiftc -swift-version 5 -module-cache-path "$PWD/swift-cache" Sources/Monitor.swift Sources/Status.swift Sources/Monitoring.swift Sources/Login.swift Sources/Review.swift Sources/ReviewPanel.swift Sources/Panel.swift Sources/JournalClipboard.swift Sources/LinkReview.swift Sources/Artwork.swift "$suite/main.swift" -o "test-$suite"
    "./test-$suite"
done
run_suite() {
    name="$1"; shift
    xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -O -module-cache-path "$PWD/swift-cache" "$@" "$name/main.swift" -o "test-$name"
    if [ "$name" = StartupTests ] && [ "$trust_test" = unavailable ]; then
        "./test-$name" --expect-unavailable-trust
    else
        "./test-$name"
    fi
}
run_suite MemoryTests Sources/Monitor.swift Sources/Memory.swift
run_suite InstanceTests Sources/Instance.swift Sources/Launch.swift
run_suite StartupTests Sources/Monitor.swift Sources/Status.swift Sources/Startup*.swift StartupTests/*Fixtures.swift
run_suite ResourceTests Sources/Resources.swift
run_suite NetworkTests Sources/NetworkReview.swift
run_suite PathTests Sources/Monitor.swift Sources/Status.swift Sources/Review.swift Sources/FirewallReview.swift Sources/SystemFirewall.swift Sources/VPN*.swift Sources/PathCheck.swift PathTests/*Fixtures.swift
run_suite PrivacyTests Sources/Monitor.swift Sources/Privacy.swift
xcrun swiftc -swift-version 5 -module-cache-path "$PWD/swift-cache" Sources/LinkReview.swift LinkTests/main.swift -o test-links
./test-links
APP="EMI.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp EMI.icns "$APP/Contents/Resources/EMI.icns"
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -Osize -whole-module-optimization -Xlinker -dead_strip -Xlinker -x -module-cache-path "$PWD/swift-cache" Sources/*.swift -o "$APP/Contents/MacOS/EMI"
codesign --force --sign - --options runtime --timestamp=none "$APP"
/bin/sh check-privacy.sh "$APP"
echo "Local build complete. $dir/$APP"
