# Smurk

A tiny macOS menu bar app for downloading videos and music. Paste a link (or grab it from your
browser tab), pick **Video** or **Audio (MP3)**, hit **Download**. Works with single videos and playlists.

- Native Swift 6 + SwiftUI, macOS 26+, Apple Silicon. Uses about 17 MB of memory when idle.
- Ships with yt-dlp, a slim FFmpeg/FFprobe (built from source) and Deno, which run straight from inside the app.
  **Settings → Built-in tools** updates them, automatically once a day if you like.

## Download

Grab the latest `Smurk-<version>.dmg` from [Releases](https://github.com/madebykunal/Smurk/releases/latest),
open it and drag Smurk to Applications. The app isn’t notarized, so the first time macOS blocks it: open
**System Settings → Privacy & Security** and click **Open Anyway**.

## Build

Only the Xcode Command Line Tools are needed.

```sh
./build.sh           # → dist/Smurk-<version>.dmg
./build.sh --fresh   # re-download the newest yt-dlp / Deno and rebuild FFmpeg first
```

## Project layout

| Path | What |
| --- | --- |
| `Sources/Smurk/App` | App entry point, menu bar popover, app state |
| `Sources/Smurk/Models` | What a link is, a download and its progress, saved settings |
| `Sources/Smurk/Services` | Running yt-dlp, quick previews, tool updates, slimming, notifications |
| `Sources/Smurk/Views` | The panel, settings and shared controls |
| `Sources/Smurk/Debug` | Debug-only screenshots and end-to-end test (not in release builds) |
| `scripts/build-ffmpeg.sh` | Builds the slim static FFmpeg/FFprobe (with LAME for MP3) |
| `scripts/fetch-tools.sh` | Downloads yt-dlp + Deno and assembles `build/Tools` |
| `scripts/slim-tools/` | Build-time runner for `Slimmer.swift` (Apple Silicon only, no duplicate files) |
| `scripts/make-icon.swift` | Draws the app icon |

Tool updates are saved to `~/Library/Application Support/Smurk/Updates` and slimmed the same way as
the built-in copies (yt-dlp: 124 MB download → 46 MB on disk).

## Automation

| Workflow | What |
| --- | --- |
| `.github/workflows/ffmpeg.yml` | Daily: when FFmpeg has a new release, builds the slim FFmpeg/FFprobe and publishes it to the [`ffmpeg` release](https://github.com/madebykunal/Smurk/releases/tag/ffmpeg). Smurk’s in-app FFmpeg update downloads from there (~6 MB). |
| `.github/workflows/release.yml` | Push a tag like `v1.3.0` → builds Smurk and attaches `Smurk-1.3.0.dmg` to a release. |

## Testing (debug build)

```sh
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
swiftc -Onone -D DEBUG -sdk $SDK -target arm64-apple-macos26.0 -swift-version 6 \
  -default-isolation MainActor -parse-as-library Sources/Smurk/**/*.swift -o build/Smurk.app/Contents/MacOS/Smurk
codesign -f -s - build/Smurk.app
SMURK_SNAPSHOT=/tmp/shots build/Smurk.app/Contents/MacOS/Smurk                        # panel screenshots
SMURK_TEST_URL=<link> [SMURK_TEST_AUDIO=1] build/Smurk.app/Contents/MacOS/Smurk       # real download
```
