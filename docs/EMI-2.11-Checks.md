# EMI 2.11 for Mac · Build 16 test report

This report covers source and synthetic tests on one Apple Silicon Mac. It does not certify a binary for distribution. The official application remains free. No paid service, new permission or live change to login, firewall or VPN settings was part of these tests.

## Reproduce the checks

From the repository root on a Mac with current Apple developer tools and a desktop session, run

```sh
cd macos
/bin/sh build.sh
/bin/sh stress.sh
/bin/sh stress.sh --asan
```

The scripts do not install or open the application. The normal build requires a positive Apple signature check. Local signing verifies integrity on the test machine. It is separate from verifying a Developer ID or notarization.

## What changed after testing

| Observation in build 15 | Expected result verified in build 16 |
| --- | --- |
| A tunnel default could contribute counters after two non-tunnel /1 routes covered that family. | Both halves supersede the default. Specific routes and the other address family remain independent. |
| A slow first VPN reading inflated the reported interval. | Time starts after the first sample. Cancellation is checked between profile queries. Oversized lists trigger no individual queries. |
| A group could admit another addition past five minutes after the oldest row expired. | Losing a group member closes the group to new entries. Both pending warnings are counted in the 0, 300, 301 second example. |
| Clock corrections could advance a warning. | A one-hour wall-clock jump cannot replace five or ten seconds of elapsed observation. |
| A detached settings control could re-enable publisher checks after a reset. | Removed controls are inert. Reset keeps the existing publisher choice. |
| Login help could point to a different copy. | Help directs the user to the installed copy they opened. The test uses simulated login states. |

## Coverage

- The standard build passed, including 43 negative privacy fixtures, 140 session checks, 197 single-session checks, 23 launch classifications, 37 signer checks, 184 startup plist cases, 96 startup context checks and 779 firewall, routing and packet checks. These are selected suite counts, not a coverage percentage.
- Five further runs each of the instance, startup and path suites passed. AddressSanitizer runs of the stress, path, startup and saved-state suites completed without a reported memory error.
- Each stress run checked 20,000 individual changes plus 16 batches of 4,500. The count covered 92,000 changes while the visible history stayed bounded at 24 rows. The same seed also exercised 10,000 links, 10,000 firewall cases, 10,000 counter pairs and 4,000 XML or binary plists. Repeated inputs are possible.
- A separate distribution check rejected the ad hoc app against an unrelated Developer ID requirement. The package check found four regular files, no additional entitlements and a valid local signature with the hardened runtime flag.

## Cost and limits

The four files in the local test bundle totalled 736,884 bytes, compared with 720,516 for build 15. To compare unchanged snapshots, each build scanned three temporary directories with 3, 0 and 2 entries, plus synthetic proxy data. Runs alternated in the order 15, 16, 16, 15, 16, 15, 15, 16. Each run warmed up for 120 cycles, then measured five blocks of 1,000 cycles. Median CPU time per cycle across 20 block means was 44.93 microseconds for build 15 and 44.85 for build 16. The ranges overlapped. These results do not establish a speedup or measure total app CPU, memory, disk traffic or battery drain.

No production account, network tunnel, filtering event, publisher installation, actual login transition or real Keychain entry was exercised by the stress suite. A real login, a long idle run and tests on more macOS versions remain necessary. The current toolchain warns about legacy Keychain calls and the system header macro for sysctl. Existing process visibility relies on libproc interfaces that may change. The work did not include independent penetration testing, notarization or a public binary release.
