#!/bin/sh
set -eu
cd "$(dirname "$0")"
/bin/sh test-privacy.sh
dir=$(mktemp -d "$PWD/build-XXXXXXXX")
echo "Building in $dir"
cp -R Sources Tests Events StatusTests InteractionTests Icon VisualTests PanelTests LinkTests ReviewTests MemoryTests NetworkTests ResourceTests PrivacyTests InstanceTests check-privacy.sh Info.plist "$dir/"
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
    "./test-$name"
}
run_suite MemoryTests Sources/Monitor.swift Sources/Memory.swift
run_suite InstanceTests Sources/Instance.swift Sources/Launch.swift
run_suite ResourceTests Sources/Resources.swift
run_suite NetworkTests Sources/NetworkReview.swift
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
