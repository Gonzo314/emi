# EMI for Mac

**EMI explains changes to your Mac in plain language.** It lives in the menu bar and watches three startup folders and your global proxy settings. When something changes, click `emi` to see what happened, what may explain it and what to check next.

**2.7 · Source and tests · Apple Silicon · macOS 14 or later**

[Download source ZIP](https://github.com/Gonzo314/emi/archive/refs/heads/main.zip) · [Mac guide and limits](macos/README.md) · [Swift source](macos/Sources) · [Build script](macos/build.sh)

## What it does

- A yellow **i** flags a change to review. A red **i** gives a specific check priority. A question mark indicates limited visibility. No indicator certifies that a Mac is safe.
- **Check My Mac** rechecks startup entries and proxy settings. An optional encrypted reference lets you compare across sessions. Review changes before saving a new reference.
- **Resources**, **Network**, **Privacy** and **Check link** run on request. Each can be turned off in Settings. Link checks inspect the address locally without loading the page.
- **About my activity** explains what EMI reads, what it keeps, and how to stop it. No telemetry, account, cloud service, external AI or administrator access is required. The official app is free, with no paid features.

## Build and test

Use an Apple Silicon Mac with current Apple developer tools and a logged-in desktop session. In the extracted source directory, run

```sh
cd macos
/bin/sh build.sh
```

The script generates the icon, runs local tests and prints the path to the resulting ad hoc signed app. It does not open or install it. This repository distributes source only. No signed installer or prebuilt app is included.

## Before opening a build

Review any events you want to keep. Quitting discards the in-memory session log. Version 2.7 takes a per-user lock before starting monitoring. It requests a normal quit only from an older local build whose signature and version it recognises. A modified build may need to be closed by hand. See [One session](macos/README.md#one-session) for the limits and the procedure for adding a version.

EMI reports only what macOS makes visible. An open connection does not tell you how many bytes an individual app sent. An active audio input does not establish that the microphone is being recorded. EMI does not block connections, change permissions or remove startup items.

## Project status

Public source snapshot for review. A software license has not yet been selected.
