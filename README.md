# EMI for Mac

**EMI explains changes to your Mac in plain language.** It watches three startup folders and your global proxy settings. Click `emi` in the menu bar to see what changed, when it happened and what to check next.

**2.11 · Build 16 · Source and tests · Apple Silicon · macOS 14 or later**

[Download 2.11 source ZIP](https://github.com/Gonzo314/emi/archive/93063dd7acf088066fc2265d644eb3c10eedc328.zip) · [Mac guide and limits](macos/README.md) · [Swift source](macos/Sources) · [Build script](macos/build.sh) · [Build 16 checks](docs/EMI-2.11-Checks.md)

**Руководство на русском языке** · [Скачать PDF](https://github.com/Gonzo314/emi/raw/refs/heads/main/docs/EMI-2.11-Guide.pdf) · [Читать на GitHub](docs/EMI-2.11-Guide.md)

## What changed in 2.11

- **Startup publishers.** After a new or changed startup entry, EMI can check a directly referenced executable offline. Two new entries can share a warning if their signed identities match within five minutes. Each original entry stays in the session log. A signature cannot establish who changed a file or whether it is safe.
- **Check My Mac → Network → Firewall.** EMI separates the setting from access to the data. A lone Off reading remains Unknown. Compare a fresh reading with the setting you saw in macOS. No rules or filtering events are collected.
- **VPN & routes.** Check visible system profiles, IPv4 and IPv6 routes, and short-term changes in matching tunnel counters separately. Third-party tunnels can exist without a connected system profile. Traffic through a tunnel cannot rule out leaks.
- **Connections** is still a separate manual TCP check. Opening Network alone starts none of these checks.

Build 16 improves cancellation and timing, excludes a fully superseded default from tunnel counts and makes the manual login instructions work with renamed copies. [Technical changes and limits](macos/README.md#changes-in-build-16).

## Updating and starting at login

1. Save any events you want to keep with **Copy log**. Turning off **Open at Login** in the old copy before you replace it prevents a stale entry. Remove a manually added item in macOS. **Quit EMI** ends the session and clears its log.
2. Keep the new app in a stable location and open it manually. Right-click **emi** and check for **2.11**. Confirm build 16 in **Get Info**. Each local build has its own identifier.
3. For a quiet start, choose **Settings → Open at Login** in the new copy. **On** means macOS allows the request. For **Off · Needs approval**, use **Login Items…** or cancel with **Remove request**. EMI never registers itself on startup.
4. After the next sign-in, look for one icon. Open the panel and check **Monitoring · 4/4** and an advancing **Checked** time over about ten seconds. EMI also reports partial coverage, missing sources and delayed checks. [How to verify monitoring](macos/README.md#what-confirms-monitoring).

## Everyday checks

- A yellow **i** flags a change to review. A red **i** gives a specific check priority. A question mark indicates limited visibility. No indicator certifies that a Mac is safe.
- **Check My Mac** rechecks startup entries and proxy settings. An optional encrypted reference lets you compare across sessions. Review changes before saving a new reference.
- **Resources**, **Network**, **Privacy** and **Check link** run on request. Each can be turned off in Settings. Link checks inspect the address locally without loading the page.
- **Copy log** replaces the clipboard on this Mac with the session journal as plain text. Review filenames before sharing. Other apps may keep a copy. EMI excludes addresses entered in **Check link** and optional reports.
- **About my activity** explains what EMI reads, what it keeps and how to stop it. No telemetry, account, cloud service, external AI or administrator access is required. The official app is free, with no paid features.

## Build and test

Use an Apple Silicon Mac with current Apple developer tools and a logged-in desktop session. In the extracted source directory, run

```sh
cd macos
/bin/sh build.sh
```

For additional tests, run `/bin/sh stress.sh` and `/bin/sh stress.sh --asan`. The build script generates the icon, runs local tests and prints the path to the resulting ad hoc signed app. It does not open or install it. The source archive contains no installer or prebuilt app.

## Limits

EMI takes a per-user lock before starting monitoring. A login start leaves an existing EMI session alone. A manual upgrade requests a normal quit only from an older local build whose signature and version EMI recognises. A modified build may need to be closed by hand. See [One session](macos/README.md#one-session) for details.

EMI reports only what macOS makes visible. An open connection does not tell you how many bytes an individual app sent. An active audio input does not establish that the microphone is being recorded. EMI does not block connections, change permissions or remove other apps’ startup items. Only your explicit choice changes EMI’s own login registration.

## Project status

Public source snapshot for review. A software license has not yet been selected.
