# EMI 2.9.2 · Local test build

A menu bar indicator for Apple Silicon Macs on macOS 14 or later. First open the new version manually. No account or administrator privileges are required. The optional saved state and tool preferences are local to the user.

## Open at Login

1. Keep one copy of this build in a stable local location. Open it, click **emi** and choose **… → Settings → Open at Login**. The switch requests a [macOS login item](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp) for this app in the current account. There is no helper, custom launch agent, daemon or automatic registration.
2. **On** means macOS currently allows this item. **Off** means the item is unregistered. **Off · Needs approval** means the request is pending or access was revoked. Choose **Login Items…** to review it in macOS or **Remove request** to unregister it. For an unknown status, check System Settings → General → Login Items & Extensions. Do not try to bypass approval. Reopen EMI Settings to read the status again. See [Apple's service states](https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.enum).
3. To verify, quit EMI normally before a planned sign-out. After signing in again, look for a single **emi** with no panel or focus change. Check the version in the menu. Look for **Monitoring · 4/4** or **Partial** and watch **Checked** advance with the panel left open for about ten seconds. Opening the panel itself can refresh the time. A manual audit alone cannot confirm them.
4. Turn **Open at Login** off before moving, replacing or deleting this build. Pending requests have a separate removal button. Verify in [Login Items](https://support.apple.com/guide/mac-help/mh15189/mac). Each local build has its own identifier. New builds cannot remove another build's login item. **Quit EMI** ends only this session. Resetting tool choices leaves login settings alone.

### If you see Item not found

The system could not find this service. This does not tell EMI whether a separate entry exists in the list. First check **Login Items… → Open at Login**. If EMI already appears, do not add a second copy.

- If EMI is absent, use the **Open at Login** switch in EMI Settings. This requests registration of the running copy once. EMI checks the status before and after the request. A changed status cancels the original action. **On** requires a system result of **enabled**.
- If the system still reports **Item not found**, the switch stays off. There is no automatic retry. **How to add…** shows instructions only. Close and reopen Settings for a fresh attempt.
- For manual setup, check the list again. Only if EMI is still absent and no approval is pending, click **+** below **Open at Login**, select that same installed EMI.app and click **Open**. For a copy installed in your home Applications folder, select `~/Applications/EMI.app`. Do not add a build, backup or duplicate. Check that the list contains EMI once.
- A manual entry may not be reflected by the switch. Manage that entry directly in macOS. To undo, select it and click **−**. [Apple's instructions](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac).

### What confirms monitoring

The initial snapshot and manual refreshes do not prove the timer is working. Starting or waking waits for a periodic check, normally within about five seconds. **Monitoring** means a recent timer result and four readable sources. **Partial** reports how many are readable. **Unavailable** means zero. After 15 seconds of awake time without a periodic result, EMI reports a delay even if another check succeeded. Last results may be stale. If the time stays unchanged, quit and reopen the app. A new timer result clears the delay. A missing icon alone cannot confirm monitoring. The OS may hide menu items or reject a local signature.

## One session

Build 13 uses `local.emi.development.b13` so Finder can open it separately from the previous series. The hidden tools preference stays in the original `local.emi.development` suite. A per-user lock gates both the status item and monitoring. Keep the empty lock file in Application Support in place. A second 2.9.2 process cannot start monitoring. On manual upgrade, a verified older local copy receives a normal Quit request. The new session waits for it to leave. Review any unsaved events before upgrading. At login, an existing session takes precedence. Login, service, restore and unrecognised startup events stay quiet.

Versions before 2.7 do not take this lock. An older copy opened later can show a second icon briefly. If a copy cannot be identified or refuses to quit, check its version and quit it manually. No automatic force quit. Check saved state access after an upgrade. Separate ad hoc signatures may affect Keychain access.

For each later local release, increment the bundle version and give it a distinct build suffix. Verify the exact predecessor against its archived source and artifacts, run `codesign --verify --strict` and inspect `codesign -dv --verbose=4` on that archive. Pin its identifier, build and CDHash in `LegacyEMI.known`. Never trust a bundle name, path or version alone. Keep the lock path and settings suite stable. After upgrading, verify the login item for the installed copy. A previous build’s login setting may not carry over. Run the independent process tests and repeat the manual handoff and refusal checks on an authorised test Mac. These local identifiers are not a public update strategy.

## Check My Mac

The button rechecks the three startup folders and global proxy settings. Choose **View local report** for coverage, warnings, a comparison when available and next steps. **Settings** separately controls Resources, Network, Privacy and Check link. These tools run on request. An in-progress check can finish after dismissal. A disabled tool cannot start a new check.

- **Resources** takes a brief sample. CPU for a process is relative to one core. Whole-machine RAM includes cache. Process memory is footprint. Estimated CPU energy is in millijoules when available. It cannot describe total battery use. Helpers remain separate.
- **Network** lists examples from visible TCP connections and listeners. An open socket can be idle or local. Totals for en* include the whole Mac. EMI does not know per-process byte totals or look up numeric addresses. The previous manual check leaves keyed fingerprints of process names in memory until the next sample, disabling Network or quitting.
- **Privacy** checks audio input activity where available. To review actual permissions, use the explicit **Open Privacy & Security** button or go to System Settings → Privacy & Security. An active input is not proof of microphone recording. No audio samples are captured.
- **Mac memory** saves one encrypted reference only after confirmation. Compare on launch or on demand. **Forget** removes the file and the matching key in the current default Keychain. If key access fails, try the same local build and original Keychain. The test target substitutes a disposable key provider.
- **About my activity** describes EMI's own use, access, records, removal and source location. Before removal, turn off Open at Login, forget the saved reference and reset tool choices. Quit EMI and move the application to the Trash.

This prototype uses libproc interfaces marked private and subject to change in the SDK. It also uses legacy Keychain calls with known deprecation warnings. Test availability on the target OS before relying on any of these results.

## Try it locally

1. Open **EMI.app**. If it starts in the background, click **emi** in the menu bar. Look for the source count and **Checked** time. The display also reports cumulative process CPU time and peak resident memory.
2. Use **Session details** to expand the in-memory activity log. With no changes it explains the baseline. Click **Hide details** to collapse it. Dismissing a panel does not acknowledge alerts.
3. Click **emi** once to hide the panel and again to reopen it. A double-click should leave it open. Try **Dismiss**, Escape while the panel has focus, and clicking another app. Each should hide only the panel. Wait a few seconds and check the timestamp after reopening it.
4. Right-click or Control-click **emi**. The commands in order are **Open panel**, **Session details**, **Check My Mac**, **About my activity**, **Settings** (⌘,) and **Quit EMI**. The ellipsis inside the panel has the same commands. Reopening the running app in Finder is an alternate route to the panel.
5. **Quit EMI** ends monitoring and discards the session history. No private data or settings need to be changed for this test.

EMI routes primary and secondary clicks directly through the status bar button. A dismissal from an earlier panel presentation is ignored once the panel reopens. While the panel is open only, AppKit delivers mouse-down signals from other apps. The handler ignores the event object, reads no location or contents and stores nothing. It is removed on dismissal. There is no global keyboard monitor. The panel handles Escape locally.

## Copy the session log

Open **View changes** or **Session details**. With at least one entry, **Copy log** copies the entire retained journal as plain text, including explanations and entries outside the scroll area. Wait for **Copied** and paste with Command-V. **Copy failed** means the write failed. Retry or select the text and use Command-C. Copying leaves the selection, scroll position and unread status unchanged. **Mark reviewed** keeps the entries available for copying.

The newest 24 entries are retained until quit. Dates and times show when EMI noticed each change. The unread count can differ from the number of entries. A group can represent several changes. The copy contains displayed names, which can be personal. Review before sharing. Manually checked links and optional reports are excluded.

The button writes only on request, replacing the clipboard with the current-host-only option. Clipboard managers and other apps may keep copies. The panel tests exercise the real writer against an isolated AppKit item without touching the general clipboard.

## Understanding a Google Updater event

Open **View changes**. A change to the metadata of an existing regular file named `com.google.GoogleUpdater.wake.plist` in your user LaunchAgents folder gets a **Google Updater · Name match only** explanation. An automatic update is one possible reason. EMI cannot verify the file, identify who changed it or tell whether anything ran. The time below the explanation is when EMI noticed the change.

The explanation stays with the original event until it leaves the 24-entry session history. It never dismisses a warning. A similar name, a symbolic link, an addition, a removal or a system-wide file gets the standard event text. The synthetic panel and session tests exercise this behavior without touching any actual startup file.

## Check a link without visiting it

Select **Check link**, paste a full HTTP or HTTPS address into the masked field, then press **Check**. The first host and any explicit port appear separately from the rest of the address. The result is cleared by editing the field, **Done** or dismissing the panel. Your system clipboard is unchanged. No link result enters the monitoring log. Verify keyboard paste, closing and reopening with a synthetic address before use.

A link containing user information triggers a red warning. An unusual port, plain HTTP, an internationalized label, a numeric host, a single label or many subdomains can prompt closer review. Ambiguous forms, including IPv6 literals and some valid URL syntax, are deliberately unsupported. Input is limited to 4096 UTF-8 bytes at review time. Internationalized names are shown in ASCII when the platform parser can convert them. See [RFC 3986](https://www.rfc-editor.org/rfc/rfc3986#section-7.6) and [RFC 5890](https://www.rfc-editor.org/rfc/rfc5890#section-2.3.2.1). This structural check cannot tell where a redirect will lead or establish trust.

## Reading the indicator

- **Normal** — monochrome emi. All four sources were readable at the last check and there are no open alerts. The initial snapshot is a reference point, not a safety verdict.
- **Limited** — dim em? during startup, after wake, when some sources are unavailable or when periodic checks are delayed. A pending alert takes precedence. The panel shows coverage or **No recent background check** if the last result may be stale.
- **Attention** — yellow i for changes awaiting review. Check View changes and choose Mark reviewed to clear the pending flag. Dismiss alone never acknowledges a change. The latest 24 entries are kept in process memory until quit, so the unread count can exceed the remaining history. A legitimate installer or VPN may also cause a change.
- **Critical** — red i for a repeated local condition requiring review. One condition is zero readable sources for at least three observations spanning at least ten seconds. The other is a regular .plist in /Library/LaunchAgents or /Library/LaunchDaemons carrying the POSIX write bit for others on two or more samples of the same file spanning five or more seconds. This checks mode bits only. It does not evaluate ACLs, infer actual write access or diagnose malware. A confirmed problem takes priority over unread changes and stays red until rechecked and resolved. The app never repairs it.
- A new alert gets two short horizontal nudges, followed by a still icon. A three-second cooldown coalesces bursts. Reduce Motion suppresses the nudges and blink. There is no sound or notification permission.

## Scope and limits

EMI reads filenames and metadata of .plist entries directly inside ~/Library/LaunchAgents, /Library/LaunchAgents and /Library/LaunchDaemons, plus the active global proxy configuration from SystemConfiguration. The file contents are never opened. Up to eight active proxy fingerprints are remembered in memory per session. A folder with more than 4,096 directory records or 1,500 matching entries is unavailable. The app contains no client for fetching PAC files, uploading samples, collecting browser activity or receiving commands. No third-party libraries are used. The binary has a local ad hoc signature and hardened runtime. It is not notarized or configured with a network-denying sandbox.

Directory events and proxy notifications trigger checks, with an additional timer roughly every five seconds and a wake observer. The OS may delay work during sleep or App Nap. Brief changes, modifications before launch and any other sources may go unseen. Peak memory can exceed the current allocation.

## Rebuild and test

Extract the source archive in a local folder. Enter the macos directory. With Apple developer tools and a current macOS SDK, run `/bin/sh build.sh`. The script makes an isolated build folder, renders the icon and the 1× and 2× previews, runs synthetic tests including an AppKit panel test with no windows (use a logged-in macOS desktop session) and builds and signs **EMI.app**. It does not open or install the application. No extra libraries are needed. Only Sources, Info.plist and the generated icon are used in the app.

The tests cover file and proxy comparisons, synthetic file events, alert and history logic, status mark bounds and routing of primary, repeated, secondary and Control-clicks, reopening, details and stale dismissal callbacks. They do not simulate macOS delivering live menu bar events. Use the manual checks above on the target Mac to confirm that behavior.

To check a local build from the macos folder, point the script at the bundle printed by the build. For example, replace build-XXXXXXXX with the actual directory. The script does not launch EMI.

```sh
/bin/sh check-privacy.sh "build-XXXXXXXX/EMI.app"
```

The check inspects selected source patterns, the app plist, signature, runtime flag and selected binary imports. Run `/bin/sh test-privacy.sh` to test the rules against temporary text fixtures. These checks do not prove runtime isolation. Recompiling with a different SDK or compiler can produce a different binary. The local ad hoc signature checks integrity and does not imply Apple endorsement.
