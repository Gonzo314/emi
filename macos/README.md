# EMI 2.11 · Build 16 for Mac

A menu bar indicator for Apple Silicon Macs on macOS 14 or later. First open the new version manually. No account or administrator privileges are required. The optional saved state and tool preferences are local to the user.

## Firewall and VPN checks

Choose **Check My Mac → Network**. Opening this menu starts no network check. The three buttons run separately. Disable **Network** in EMI Settings to hide all three. No new permission, subscription, background polling, telemetry or test traffic. These reports do not affect the menu bar indicator, journal, saved reference or login setting.

### Firewall

Choose **Firewall** to read the application firewall configuration once. EMI runs only Apple's fixed `/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate` query, without a shell or arguments from the user. It never reads the rules, changes Stealth Mode or requests administrator access.

- **On** means the system utility reported an enabled configuration. An empty list of exceptions is compatible with On.
- **Unknown** includes a disabled response that could have come from restricted access, even if the command exited successfully. Failure, conflicting evidence, unexpected output, a timeout and an expired sample also produce Unknown. A running service cannot establish filtering.
- To compare, click **System Settings** and go to [Network → Firewall](https://support.apple.com/guide/mac-help/change-firewall-settings-on-mac-mh11783/mac). Leave the switch alone. Return to EMI, reopen **Firewall** if needed, click **Compare…** and choose the position you just saw. **Off** requires both your report of Off and a fresh matching response. A discrepancy remains Unknown. The comparison is voluntary and applies only to that result. Refresh asks the system again without reusing your answer.
- **Filtering** has no event data. EMI cannot confirm a blocked or allowed connection from a switch. It does not collect firewall or connection logs for this purpose.

### VPN & routes

Choose **VPN & routes** for two local snapshots taken roughly 0.65 seconds apart. EMI shows each source separately.

1. **System VPN** covers profiles visible to the public [SystemConfiguration status API](https://developer.apple.com/documentation/systemconfiguration/scnetworkconnectiongetstatus%28_%3A%29). A disconnected or missing profile can coexist with a tunnel managed by another client.
2. **Routes** reports IPv4 and IPv6 independently. EMI recognises a tunnel default, [two complementary /1 routes](https://openvpn.net/community-docs/community-articles/openvpn-2-6-manual/), more specific routes, and possible host exceptions such as a path to the VPN server. A single host route cannot identify that server. A missing route does not establish that the address family is disabled. Local, link-local, scoped, reject and cached routes are excluded. The summary describes route shapes, not actual delivery to any destination.
3. **Tunnel packets** compares counters on candidate tunnel interfaces with a visible route. Two complementary /1 routes exclude the superseded default from that family’s counter selection. A specific route or the other family can still select that interface. Missing or reset counters, inconsistent paths and changes of visible profile status can make this unknown. A zero delta describes only this interval. A packet can be counted on more than one interface. The report cannot identify which app sent it. A change of gateway alone can be missed if the interface and route shape stay the same.

If the readings disagree, check your VPN client and repeat the sample after the network settles. Interface type is a hint. This check cannot prove VPN coverage, encryption, or absence of leaks. No DNS or IP lookup, traffic capture, address history or application list is needed. The separate **Connections** report retains its existing scope.

### Time limits and privacy

EMI waits up to 1.5 seconds for the firewall command after launch. The panel stops waiting for either report after four seconds. A slow OS call can finish later and its result is discarded. The displayed reading expires after one minute. Check again manually. Closing the panel discards the report and stops further profile queries between service calls. More than 16 candidate profiles gives an unknown service status without polling the first 16. No repeated timer or additional background check is created.

## Startup publishers

**Settings → Startup publishers** is on by default for new or modified startup entries. Switch it off for metadata-only monitoring. It does not change macOS login permissions. Resetting the four on-demand tools leaves this setting alone. Turning it off drops queued checks. One ongoing check may finish, but its result is discarded. Existing explanations stay in the session journal until evicted or you quit. Enabling it again does not rescan old entries.

**Example.** A user agent and a system daemon appear two minutes apart. Both point directly to copies of the same signed helper. In **View changes** you can see one yellow alert with the verified signer, a short label derived from the signing identifier, location categories and two dated source lines. **Copy log** includes both. A different signed identifier from the same company gets its own alert.

- EMI groups distinct, unreviewed **additions** within a five-minute span after matching the signing team, full signing identifier and publisher. Counts may settle as local checks finish. Modifications, removals, unverified entries, critical warnings and proxy changes stay distinct. **Mark reviewed** is always your choice.
- A matching local package receipt within ten minutes of observation can explain the timing. A file creation time alone gives a weaker clue. Installers and their helpers often use different identifiers. No time match proves which app created the entry or that it ran.
- A signature identifies the executable signer. It does not certify the startup command, its arguments, every resource, the purpose of the change or the safety of the app. If you did not expect it, check what you installed or updated before marking it reviewed.
- Verification covers supported direct launches in common local app, helper and system directories. EMI checks Apple platform code and Developer ID Application signatures using the system Security framework with network access disabled for validation. A store signature that does not identify a developer, a script, an indirect command, a nonstandard path, ambiguous arguments or unavailable data can leave the publisher unknown.
- The periodic comparison reads metadata. After a change, a separate serial queue can read up to 64 KiB of a regular startup plist, check a direct executable and look for one exact-ID receipt. It never runs the target. Entries with unsupported file metadata skip the queue. Up to six jobs are admitted per rolling minute. The signature budget is 64 MiB of candidate file sizes per minute. This is not a measurement of disk traffic. Skipped checks leave a visible alert. There is no new polling timer or persistent publisher database.

## Open at Login

1. Keep one copy of this build in a stable local location. Open it, click **emi** and choose **… → Settings → Open at Login**. The switch requests a [macOS login item](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp) for this app in the current account. There is no helper, custom launch agent, daemon or automatic registration.
2. **On** means macOS currently allows this item. **Off** means the item is unregistered. **Off · Needs approval** means the request is pending or access was revoked. Choose **Login Items…** to review it in macOS or **Remove request** to unregister it. For an unknown status, check System Settings → General → Login Items & Extensions. Do not try to bypass approval. Reopen EMI Settings to read the status again. See [Apple's service states](https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.enum).
3. To verify, quit EMI normally before a planned sign-out. After signing in again, look for a single **emi** with no panel or focus change. Check the version in the menu. Look for **Monitoring · 4/4** or **Partial** and watch **Checked** advance with the panel left open for about ten seconds. Opening the panel itself can refresh the time. A manual audit alone cannot confirm them.
4. Turn **Open at Login** off before moving, replacing or deleting this build. Pending requests have a separate removal button. Verify in [Login Items](https://support.apple.com/guide/mac-help/mh15189/mac). Each local build has its own identifier. New builds cannot remove another build's login item. **Quit EMI** ends only this session. Resetting tool choices leaves login settings alone.

### If you see Item not found

The system could not find this service. This does not tell EMI whether a separate entry exists in the list. First check **Login Items… → Open at Login**. If EMI already appears, do not add a second copy.

- If EMI is absent, use the **Open at Login** switch in EMI Settings. This requests registration of the running copy once. EMI checks the status before and after the request. A changed status cancels the original action. **On** requires a system result of **enabled**.
- If the system still reports **Item not found**, the switch stays off. There is no automatic retry. **How to add…** shows instructions only. Close and reopen Settings for a fresh attempt.
- For manual setup, check the list again. Only if EMI is still absent and no approval is pending, click **+** below **Open at Login**, select the installed copy you opened and click **Open**. If several copies have similar names, verify the version and build in **Get Info** first. Do not add a build, backup or duplicate. Check that the list contains EMI once.
- A manual entry may not be reflected by the switch. Manage that entry directly in macOS. To undo, select it and click **−**. [Apple's instructions](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac).

### What confirms monitoring

The initial snapshot and manual refreshes do not prove the timer is working. Starting or waking waits for a periodic check, normally within about five seconds. **Monitoring** means a recent timer result and four readable sources. **Partial** reports how many are readable. **Unavailable** means zero. After 15 seconds of awake time without a periodic result, EMI reports a delay even if another check succeeded. Last results may be stale. If the time stays unchanged, quit and reopen the app. A new timer result clears the delay. A missing icon alone cannot confirm monitoring. The OS may hide menu items or reject a local signature.

## One session

Build 16 uses `local.emi.development.b16` so Finder can open it separately from the previous series. The hidden tools preference stays in the original `local.emi.development` suite. A per-user lock gates both the status item and monitoring. Keep the empty lock file in Application Support in place. A second 2.11 process cannot start monitoring. On manual upgrade, a verified older local copy receives a normal Quit request. The new session waits for it to leave. Review any unsaved events before upgrading. At login, an existing session takes precedence. Login, service, restore and unrecognised startup events stay quiet.

Versions before 2.7 do not take this lock. An older copy opened later can show a second icon briefly. If a copy cannot be identified or refuses to quit, check its version and quit it manually. No automatic force quit. Check saved state access after an upgrade. Separate ad hoc signatures may affect Keychain access.

For each later local release, increment the bundle version and give it a distinct build suffix. Verify the exact predecessor against its archived source and artifacts, run `codesign --verify --strict` and inspect `codesign -dv --verbose=4` on that archive. Pin its identifier, build and CDHash in `LegacyEMI.known`. Never trust a bundle name, path or version alone. Keep the lock path and settings suite stable. After upgrading, verify the login item for the installed copy. A previous build’s login setting may not carry over. Run the independent process tests and repeat the manual handoff and refusal checks on an authorised test Mac. These local identifiers are not a public update strategy.

## Check My Mac

The button rechecks the three startup folders and global proxy settings. Choose **View local report** for coverage, warnings, a comparison when available and next steps. **Settings** separately controls Resources, Network, Privacy and Check link. These tools run on request. An in-progress check can finish after dismissal. A disabled tool cannot start a new check.

- **Resources** takes a brief sample. CPU for a process is relative to one core. Whole-machine RAM includes cache. Process memory is footprint. Estimated CPU energy is in millijoules when available. It cannot describe total battery use. Helpers remain separate.
- **Network → Connections** lists examples from visible TCP connections and listeners. An open socket can be idle or local. Totals for en* include the whole Mac. EMI does not know per-process byte totals or look up numeric addresses. The previous manual check leaves keyed fingerprints of process names in memory until the next sample, disabling Network or quitting.
- **Privacy** checks audio input activity where available. To review actual permissions, use the explicit **Open Privacy & Security** button or go to System Settings → Privacy & Security. An active input is not proof of microphone recording. No audio samples are captured.
- **Mac memory** saves one encrypted reference from a fresh reading taken after confirmation. Compare on launch or on demand. **Forget** removes the file and the matching key in the current default Keychain. If key access fails, try the same local build and original Keychain. The test target substitutes a disposable key provider.
- **About my activity** describes EMI's own use, access, records, removal and source location. Before removal, turn off Open at Login, forget the saved reference and reset tool choices. Reset restores the four tools and preserves your Startup publishers choice. If you switched publishers off, that preference remains. Quit EMI and move the application to the Trash.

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

The newest 24 entries are retained until quit. Dates and times show when EMI noticed each change. The unread count can differ from the number of entries. A group can represent several changes. The copy includes displayed filenames and any publisher explanations, which can be personal. It omits target paths, launch arguments and certificate details. Review before sharing. Manually checked links and optional reports are excluded.

The button writes only on request, replacing the clipboard with the current-host-only option. Clipboard managers and other apps may keep copies. The panel tests exercise the real writer against an isolated AppKit item without touching the general clipboard.

## Understanding a Google Updater event

With **Startup publishers** off, open **View changes**. A change to the metadata of an existing regular file named `com.google.GoogleUpdater.wake.plist` in your user LaunchAgents folder gets a **Google Updater · Name match only** explanation. An automatic update is one possible reason. EMI cannot verify the file, identify who changed it or tell whether anything ran. The time below the explanation is when EMI noticed the change.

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

EMI reads filenames and metadata of .plist entries directly inside ~/Library/LaunchAgents, /Library/LaunchAgents and /Library/LaunchDaemons, plus the active global proxy configuration from SystemConfiguration. The baseline and periodic comparisons use metadata only. See [Startup publishers](#startup-publishers) for the separate, optional check after a change. Up to eight active proxy fingerprints are remembered in memory per session. A folder with more than 4,096 directory records or 1,500 matching entries is unavailable. The app contains no client for fetching PAC files, uploading samples, collecting browser activity or receiving commands. No third-party libraries are used. The binary has a local ad hoc signature and hardened runtime. It is not notarized or configured with a network-denying sandbox.

Directory events and proxy notifications trigger checks, with an additional timer roughly every five seconds and a wake observer. The OS may delay work during sleep or App Nap. Brief changes, modifications before launch and any other sources may go unseen. Peak memory can exceed the current allocation.

## Changes in build 16

- Time thresholds for warnings and grouping use the watcher’s elapsed time. Changing the calendar clock does not advance them. If a grouped row leaves the 24-entry log, that group stops accepting new members.
- Discarded settings controls cannot reactivate a choice. The manual login instructions refer to the installed copy you opened, even if it has been renamed.
- Closing Resources during its one-second wait cancels the second sample. The connections check computes fingerprints and formats its report outside the history lock. The network report times the interval between samples.
- Build 15 and build 16 are separate local identities. Review the old login entry and the saved reference before switching.

## Rebuild and test

Extract the source archive in a local folder. Enter the macos directory. With Apple developer tools and a current macOS SDK, run `/bin/sh build.sh`. The script makes an isolated build folder, renders the icon and the 1× and 2× previews, runs synthetic tests including startup grouping, signature limits and an AppKit panel test with no windows (use a logged-in macOS desktop session) and builds and signs **EMI.app**. It does not open or install the application. No extra libraries are needed. Only Sources, Info.plist and the generated icon are used in the app.

The standard build requires a positive Apple signature check on a system fixture. A restricted local builder where the system verifier itself returns `CSSMERR_TP_NOT_TRUSTED` for `/usr/bin/true` can run `/bin/sh build.sh --test-unavailable-trust` to test rejection of unverified code. The flag is refused if the system control succeeds or reports a different failure. This does not test positive Apple trust. It changes only the test invocation. The application code, signature, privacy and bundle checks are identical. Run the standard suite in a trusted environment before any release.

PathTests use synthetic routing messages, profile statuses, counter samples and firewall responses. ReviewTests exercise both appearances without opening a window. None of these tests changes firewall or VPN settings.

The tests cover file and proxy comparisons, synthetic file events, alert and history logic, status mark bounds and routing of primary, repeated, secondary and Control-clicks, reopening, details and stale dismissal callbacks. They do not simulate macOS delivering live menu bar events. Use the manual checks above on the target Mac to confirm that behavior.

To check a local build from the macos folder, point the script at the bundle printed by the build. For example, replace build-XXXXXXXX with the actual directory. The script does not launch EMI.

```sh
/bin/sh check-privacy.sh "build-XXXXXXXX/EMI.app"
```

The check inspects selected source patterns, the app plist, signature, runtime flag and selected binary imports. Run `/bin/sh test-privacy.sh` to test the rules against temporary text fixtures. These checks do not prove runtime isolation. Recompiling with a different SDK or compiler can produce a different binary. The local ad hoc signature checks integrity and does not imply Apple endorsement.


### Additional regression runs

Run each command from this directory. The optional runs use a fixed seed and synthetic inputs. They neither start EMI nor use real network services, login entries, user applications or Keychain records.

```sh
/bin/sh stress.sh
/bin/sh stress.sh --asan
```

The second command enables AddressSanitizer for the test executable. Both modes check 20,000 changes with access gaps and duplicate snapshots, 16 bursts of 4,500 changes, 10,000 examples each for links, firewall replies and counter pairs, and 4,000 launch plists. Counts describe iterations, including repeated values. A successful run only covers the tested inputs. See [the build 16 test report](../docs/EMI-2.11-Checks.md).
