#!/bin/sh
# Only edit a temporary copy. These fixtures are data and are never compiled.
set -eu
cd "$(dirname "$0")"
/bin/sh check-privacy.sh
d=$(mktemp -d "$PWD/build-privacy-XXXXXXXX")
trap 'rm -f "$d/Sources/VPNRoutes.swift" "$d/Sources/VPNSignals.swift" "$d/Sources/SystemFirewall.swift" "$d/Sources/Fixture.swift" "$d/Sources/JournalClipboard.swift" "$d/Sources/SystemLogin.swift" "$d/Sources/StartupSigner.swift" "$d/Info.plist" "$d/check-privacy.sh"; rmdir "$d/Sources" "$d"' EXIT
cp Info.plist check-privacy.sh "$d"
mkdir "$d/Sources"
rejections=0
expect_rejection() {
    rejections=$((rejections+1))
    if /bin/sh "$d/check-privacy.sh" > /dev/null 2>&1; then
        echo "Review missed a fixture." >&2
        exit 1
    fi
}
for line in 'Process()' 'NSTask()' 'socketfilterfw' 'SCNetworkConnectionStart(' 'SCDynamicStoreSetValue(' 'OSLogStore' 'import Network' 'URLSession.shared' 'NSAppleScript' 'NSPasteboard.general' 'UserDefaults.standard' 'socket(' 'NSWorkspace.shared.open(' 'AudioHardwareCreateProcessTap' 'TCC.db' 'SecItemCopyMatching' 'O_WRONLY' 'import Security' 'import CoreAudio' 'app.forceTerminate()' 'app.terminate()' 'kill(' 'O_CREAT' 'JournalClipboard.write("automatic")' 'writeLog("automatic")' 'PasteboardCopyItemFlavorData('; do
    printf 'import Foundation\n%s\n' "$line" > "$d/Sources/Fixture.swift"
    expect_rejection
done
for line in 'import ServiceManagement' 'SMAppService.mainApp.register()' 'SMLoginItemSetEnabled(' 'login.apply(true,from:.off)' 'login.apply(true,from:.missing)' 'login.change(true)' 'login.openSettings()' 'changeLogin(true)' 'LSSharedFileListInsertItemURL('; do
    printf 'import Foundation\n%s\n' "$line" > "$d/Sources/Fixture.swift"
    expect_rejection
done
printf 'import Foundation\n' > "$d/Sources/Fixture.swift"
sed 's/\.noNetworkAccess/\.none/' Sources/StartupSigner.swift > "$d/Sources/StartupSigner.swift"
expect_rejection
cp Sources/StartupSigner.swift "$d/Sources/"
sed 's/--getglobalstate/--listapps/' Sources/SystemFirewall.swift > "$d/Sources/SystemFirewall.swift"
expect_rejection
cp Sources/SystemFirewall.swift "$d/Sources/"
for adapter in VPNRoutes VPNSignals; do
    printf '\n// Unreviewed fixture change\n' >> "$d/Sources/$adapter.swift"
    expect_rejection
    cp "Sources/$adapter.swift" "$d/Sources/"
done
cp Sources/SystemLogin.swift "$d/Sources/"
printf '\ntry SMAppService.mainApp.register()\n' >> "$d/Sources/SystemLogin.swift"
expect_rejection
cp Sources/SystemLogin.swift "$d/Sources/"
sed 's/\.currentHostOnly/[]/' Sources/JournalClipboard.swift > "$d/Sources/JournalClipboard.swift"
expect_rejection
cp Sources/JournalClipboard.swift "$d/Sources/"
printf '\n_ = board.string(forType: .string)\n' >> "$d/Sources/JournalClipboard.swift"
expect_rejection
cp Sources/JournalClipboard.swift "$d/Sources/"
/bin/sh "$d/check-privacy.sh"
/usr/bin/plutil -insert NSMicrophoneUsageDescription -string Fixture "$d/Info.plist"
expect_rejection
echo "$rejections negative privacy fixtures rejected."
