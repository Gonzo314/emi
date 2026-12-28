#!/bin/sh
# Flag known changes for human review. This cannot prove a binary is safe.
set -eu
cd "$(dirname "$0")"
export LC_ALL=C
/usr/bin/plutil -lint Info.plist
plist=$(/usr/bin/plutil -convert xml1 -o - Info.plist)
principal=$(/usr/bin/plutil -extract NSPrincipalClass raw -o - Info.plist)
build=$(/usr/bin/plutil -extract CFBundleVersion raw -o - Info.plist)
[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - Info.plist)" = "local.emi.development.b$build" ] || exit 1
[ "$(/usr/bin/plutil -extract LSMultipleInstancesProhibited raw -o - Info.plist)" = true ] || exit 1
[ "$(/usr/bin/plutil -extract LSUIElement raw -o - Info.plist)" = true ] || exit 1
[ "$principal" = NSApplication ] || { echo "Review application entry point." >&2; exit 1; }
if printf '%s\n' "$plist" | /usr/bin/grep -E 'CFBundle(URLTypes|DocumentTypes)|NSAppleEvents|NSMicrophone|NSCamera|NSServices|NSBonjour|NSLocalNetwork|NSBluetooth|NSLocation|NSContacts|NSSystemExtension'; then
    echo "New entry point or permission needs review." >&2
    exit 1
fi
for source in Sources/*.swift; do
    [ -r "$source" ] && [ -f "$source" ] && [ ! -L "$source" ] || exit 1
    # Only this byte-for-byte reviewed adapter can start a read-only query.
    # It accepts no arguments, reads no rule list and can stop only its own query.
    case "$source" in
        Sources/SystemFirewall.swift)
            hash=$(/usr/bin/shasum -a 256 "$source" | /usr/bin/cut -d ' ' -f 1)
            [ "$hash" = "44e8b977836fd0c8f93e0979af69b57b06667f783ec0cbf040f6d614817ffe64" ] || exit 1
            continue ;;
        Sources/VPNRoutes.swift)
            hash=$(/usr/bin/shasum -a 256 "$source" | /usr/bin/cut -d ' ' -f 1)
            [ "$hash" = "be77b1a50b4047fc20d323cd2d2d6be73a76a4eff1ed286d20e6bd1827d70bfc" ] || exit 1 ;;
        Sources/VPNSignals.swift)
            hash=$(/usr/bin/shasum -a 256 "$source" | /usr/bin/cut -d ' ' -f 1)
            [ "$hash" = "8b248ec03336aaf3a2d6b9b9063dbd7be6b87c29a4cd13d306d85f31b6ad9297" ] || exit 1 ;;
    esac
    if /usr/bin/grep -Eq 'SCNetworkConnection(Start|Stop|Schedule)|SCDynamicStore(SetValue|SetMultiple|Add|Remove)|SCPreferences(Set|Commit)|OSLogStore|CGWindowList' "$source"; then exit 1; fi
    if [ "$source" != Sources/Watcher.swift ] && /usr/bin/grep -Eq 'SCDynamicStoreSet' "$source"; then exit 1; fi
    if /usr/bin/grep -nE 'https?://|URLSession|NSURLConnection|NWConnection|NWListener|WebSocket|WebView|NSAppleScript|NSXPC|NSTask|socketfilterfw|Process[(.]|FileHandle|\.write\(to:|CGEventTap|CGWindowList|AVCapture|AudioDeviceStart|AudioHardwareCreateProcessTap|AudioQueueNewInput|TCC\.db|(^|[^[:alnum:]_])(socket|connect|sendto|listen|execve|posix_spawn|popen|system|dlopen)[[:space:]]*\(' "$source"; then
        echo "Review new I/O, storage, messaging or command code." >&2
        exit 1
    else
        [ "$?" -eq 1 ] || exit 1
    fi
    # Only the main application, via the small reviewed ServiceManagement adapter.
    # Review the call sites too. No helper, agent, daemon or startup registration.
    if [ "$source" = Sources/SystemLogin.swift ]; then
        hash=$(/usr/bin/shasum -a 256 "$source" | /usr/bin/cut -d ' ' -f 1)
        [ "$hash" = "56a3176cc55dc0e9089995c9ccbb1cf743b3fd6d317582e2f39f6f6e1d9ad6ca" ] || exit 1
    elif /usr/bin/grep -Eq 'ServiceManagement|SMAppService|SMLoginItem|SMJob|LSSharedFileList|[.](un)?register[[:space:]]*\(' "$source"; then
        exit 1
    fi
    routes=$(/usr/bin/grep -E 'changeLogin|[.]apply\(|[.]openSettings\(|[.]change\(|try change\(' "$source" || :)
    case "$source" in
        Sources/Login.swift)
            routes=$(printf '%s\n' "$routes" | /usr/bin/grep -Fvx \
                -e '        do { try change(enabled) } catch { failed = true }' || :) ;;
        Sources/ReviewPanel.swift)
            routes=$(printf '%s\n' "$routes" | /usr/bin/grep -Fvx \
                -e '        button("Login Items…",21,y,141) { [weak self] in self?.login.openSettings() }' \
                -e '            self.changeLogin(false)' \
                -e '        changeLogin(enabled)' \
                -e '    private func changeLogin(_ enabled: Bool) {' \
                -e '        let result = login.apply(enabled,from:displayedLogin)' || :) ;;
    esac
    [ -z "$routes" ] || exit 1
    # Allow exactly one small, write-only clipboard adapter and its explicit UI path.
    # Recheck plain text, currentHostOnly and lack of reads before updating this hash.
    if [ "$source" = Sources/JournalClipboard.swift ]; then
        hash=$(/usr/bin/shasum -a 256 "$source" | /usr/bin/cut -d ' ' -f 1)
        [ "$hash" = "6858435c95566f069291c44f759bb820d24fac7312dc23f3b14a36b23c9db040" ] || exit 1
    else
        if /usr/bin/grep -Eq 'NSPasteboard|Pasteboard(Create|Copy|Get|Put|Clear)' "$source"; then exit 1; fi
        extra=$(/usr/bin/grep -E 'JournalClipboard|writeLog' "$source" || :)
        if [ "$source" = Sources/Panel.swift ]; then
            extra=$(printf '%s\n' "$extra" | /usr/bin/grep -Fvx \
              -e '    var writeLog: (String) -> Bool = { JournalClipboard.write($0) }' \
              -e '        let copied = writeLog("EMI  ·  " + detailsTitle.stringValue + "  ·  " + headline.stringValue' || :)
        fi
        [ -z "$extra" ] || exit 1
    fi
    # Fail on new preferences, storage, keychain, audio capture or app launches.
    # Match the exact reviewed settings lines, never an entire module.
    case "$source" in
        Sources/LocalChecks.swift)
            extra=$(/usr/bin/grep -E 'UserDefaults|store\?' "$source" | /usr/bin/grep -Fvx \
                -e '    private static let store = UserDefaults(suiteName:"local.emi.development")' \
                -e '        let names = store?.stringArray(forKey:key) ?? []' \
                -e '            store?.removeObject(forKey:key)' \
                -e '            store?.set(names, forKey:key)' || :)
            [ -z "$extra" ] || exit 1 ;;
        *) if /usr/bin/grep -q 'UserDefaults' "$source"; then exit 1; fi ;;
    esac
    if [ "$source" != Sources/Memory.swift ]; then
        if /usr/bin/grep -Eq 'SecItem|SecKeychain|O_WRONLY|unlinkat|renameat|mkdirat|Darwin\.write' "$source"; then exit 1; fi
        extra=$(/usr/bin/grep -E 'import Security|O_RDWR|O_CREAT|\.terminate\(\)' "$source" || :)
        if [ "$source" = Sources/Instance.swift ]; then
            extra=$(printf '%s\n' "$extra" | /usr/bin/grep -Fvx \
              -e 'import Security' \
              -e '        let fd = open(file,O_RDWR | O_CREAT | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC,0o600)' \
              -e '                    _ = app.terminate()' || :)
        fi
        if [ "$source" = Sources/StartupSigner.swift ]; then
            extra=$(printf '%s\n' "$extra" | /usr/bin/grep -Fvx -e 'import Security' || :)
            # Recheck the offline flags, certificate requirements and identity binding before updating this hash.
            hash=$(/usr/bin/shasum -a 256 "$source" | /usr/bin/cut -d ' ' -f 1)
            [ "$hash" = "aecaf668b91637ae3e0e31089b7dc29e093ece888d2175442b5a6bc25d21919a" ] || exit 1
        fi
        [ -z "$extra" ] || exit 1
    fi
    if /usr/bin/grep -Eq 'forceTerminate|(^|[^[:alnum:]_])(kill|killpg|raise|system|execv)[[:space:]]*\(' "$source"; then exit 1; fi
    if [ "$source" != Sources/Privacy.swift ] && /usr/bin/grep -Eq 'import CoreAudio|AudioObjectGet' "$source"; then exit 1; fi
    if /usr/bin/grep -Eq 'NSWorkspace.*\.open|x-apple\.systempreferences' "$source"; then
        [ "$source" = Sources/main.swift ] || exit 1
        /usr/bin/grep -Fxq '        let settings = URL(fileURLWithPath:"/System/Applications/System Settings.app")' "$source" || exit 1
        extra=$(/usr/bin/grep -E 'NSWorkspace.*\.open|x-apple\.systempreferences' "$source" | /usr/bin/grep -Fvx \
          -e '              let page = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy") else { return }' \
          -e '            NSWorkspace.shared.openApplication(at:settings,configuration:.init(),completionHandler:nil)' \
          -e '        NSWorkspace.shared.open([page],withApplicationAt:settings,configuration:.init(),completionHandler:nil)' || :)
        [ -z "$extra" ] || exit 1
    fi
done
imports=$(/usr/bin/grep -hE '^[[:space:]]*import ' Sources/*.swift)
if printf '%s\n' "$imports" | /usr/bin/grep -vEx 'import (AppKit|CryptoKit|Foundation|Darwin|SystemConfiguration|Security|CoreAudio|ServiceManagement)'; then
    echo "Review new dependencies." >&2
    exit 1
fi
if [ "$#" -eq 1 ]; then
    app="$1"
    /usr/bin/codesign --verify --strict --verbose=2 "$app"
    /usr/bin/codesign -dv --verbose=4 "$app" 2>&1 | /usr/bin/grep -q 'flags=.*runtime'
    # This local build is entitlement-free. Re-review before changing that contract.
    rights=$(/usr/bin/codesign -d --entitlements - "$app" 2>/dev/null)
    [ -z "$rights" ] || { echo "Unexpected application entitlements." >&2; exit 1; }
    [ -d "$app" ] && [ ! -L "$app" ] || exit 1
    unusual=$(/usr/bin/find "$app" ! -type d ! -type f -print)
    [ -z "$unusual" ] || { echo "Unexpected non-regular bundle item." >&2; exit 1; }
    # The four regular files are known. Check each before counting.
    for path in Info.plist MacOS/EMI Resources/EMI.icns _CodeSignature/CodeResources; do
        [ -f "$app/Contents/$path" ] || exit 1
    done
    [ "$(/usr/bin/find "$app" -type f | /usr/bin/wc -l)" -eq 4 ] || exit 1
    cmp Info.plist "$app/Contents/Info.plist"
    imports=$(/usr/bin/nm -u "$app/Contents/MacOS/EMI")
    [ -n "$imports" ] || exit 1
    if printf '%s\n' "$imports" | /usr/bin/grep -E ' (_(socket|connect|listen|sendto|posix_spawn|execve|system|popen)|.*(NSURLSession|NSAppleScript|NSXPCConnection|AVCaptureSession|NWConnection))$'; then
        echo "Review unexpected binary imports." >&2
        exit 1
    fi
fi
echo "Privacy review checks passed (static only)."
