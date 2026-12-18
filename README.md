# EMI for Mac

**EMI explains changes to your Mac in plain language.** It lives in the menu bar and watches three startup folders and your global proxy settings. When something changes, click `emi` to see what happened, what may explain it and what to check next.

**2.9 · Source and tests · Apple Silicon · macOS 14 or later**

[Download 2.9 source ZIP](https://github.com/Gonzo314/emi/archive/c744cc191c72d8486fbe031281f9a20e09619639.zip) · [Mac guide and limits](macos/README.md) · [Swift source](macos/Sources) · [Build script](macos/build.sh)

**Руководство на русском языке** · [Скачать PDF](https://github.com/Gonzo314/emi/raw/refs/heads/main/docs/EMI-2.9-Guide.pdf) · [Читать на GitHub](docs/EMI-2.9-Guide.md)

## What it does

- A yellow **i** flags a change to review. A red **i** gives a specific check priority. A question mark indicates limited visibility. No indicator certifies that a Mac is safe.
- **Check My Mac** rechecks startup entries and proxy settings. An optional encrypted reference lets you compare across sessions. Review changes before saving a new reference.
- **Resources**, **Network**, **Privacy** and **Check link** run on request. Each can be turned off in Settings. Link checks inspect the address locally without loading the page.
- **About my activity** explains what EMI reads, what it keeps, and how to stop it. No telemetry, account, cloud service, external AI or administrator access is required. The official app is free, with no paid features.

## New in 2.9

- **Open at Login** is optional. Choose **emi → … → Settings → Open at Login** to ask macOS to start EMI quietly in the menu bar. No helper or self-registration. If approval is pending, review **Login Items…** or choose **Remove request**. Turn it off before replacing this build.
- **Monitoring** appears after an actual periodic check with four readable sources. EMI distinguishes startup, partial coverage, zero sources and a delayed check. Check the time twice about ten seconds apart. A login permission alone cannot confirm monitoring.
- A login start leaves an existing EMI session alone. A manual upgrade still requests a normal quit from known older builds. [Setup, verification and removal](macos/README.md#open-at-login).

## Copy the session log

Open **View changes** or **Session details** and click **Copy log**. When the button says **Copied**, paste the text with Command-V. This includes the status, explanations and up to 24 recent entries, including reviewed entries and those outside the visible area. Copying leaves the unread count and your selection unchanged. **Mark reviewed** clears the unread indicators and keeps the entries.

Each event shows the local date and time when EMI detected it. Single spaces between words in startup filenames are now easier to read. EMI still filters control characters and shortens long names.

**Copy log** replaces the clipboard on this Mac with plain text. Review filenames before sharing. Other apps may keep a copy. EMI does not send the journal anywhere. Addresses entered in **Check link** and optional reports are excluded.

## Build and test

Use an Apple Silicon Mac with current Apple developer tools and a logged-in desktop session. In the extracted source directory, run

```sh
cd macos
/bin/sh build.sh
```

The script generates the icon, runs local tests and prints the path to the resulting ad hoc signed app. It does not open or install it. No signed installer or prebuilt app is included.

## Before opening a build

Review any events you want to keep. Quitting discards the in-memory session log. EMI takes a per-user lock before starting monitoring. It requests a normal quit only from an older local build whose signature and version it recognises. A modified build may need to be closed by hand. See [One session](macos/README.md#one-session) for the limits and the procedure for adding a version.

EMI reports only what macOS makes visible. An open connection does not tell you how many bytes an individual app sent. An active audio input does not establish that the microphone is being recorded. EMI does not block connections, change permissions or remove other apps’ startup items. Only your explicit choice changes EMI’s own login registration.

## Project status

Public source snapshot for review. A software license has not yet been selected.
