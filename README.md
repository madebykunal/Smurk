# Smurk

A tiny macOS menu bar app for downloading videos and music. Paste a link (or grab it from your
browser tab), pick **Video** or **Audio**, hit **Download**. Works with single videos and playlists.

- **Video:** the Quality menu lists only what each video really has, every frame rate separately
  (e.g. “4K (2160p) · 60fps · HDR”, “1080p · 60fps”, “1080p · 30fps”). Up to 1080p saves H.264 + AAC
  as MP4 (plays everywhere); above 1080p saves the best streams untouched (AV1/VP9) as MKV (VLC, IINA).
- **Audio:** the video’s own tracks, saved as they are (e.g. “Opus · 160 kbps”, “AAC · 130 kbps”), or MP3.
  **Settings → Downloads → More Audio Formats** adds AAC, Opus, FLAC, ALAC and WAV conversions.
- **Settings** keep a preferred quality and audio; each video preselects the closest option it has.

- Native Swift 6 + SwiftUI, macOS 26+, Apple Silicon. Uses about 17 MB of memory when idle.
- About 50 MB installed (22 MB download). Ships with yt-dlp and a slim FFmpeg/FFprobe (built from source),
  which run straight from inside the app; YouTube's JavaScript runs on macOS's own engine (JavaScriptCore).
  The tools update themselves once a day (or from **Settings → General → Updates**); every update is checked
  against the SHA-256 its release publishes before it's installed.

## Download

Grab the latest `Smurk-<version>.dmg` from [Releases](https://github.com/madebykunal/Smurk/releases/latest),
open it and drag Smurk to Applications. The app isn’t notarized, so the first time macOS blocks it: open
**System Settings → Privacy & Security** and click **Open Anyway**.

## Build

Only the Xcode Command Line Tools are needed.

```sh
./build.sh           # → dist/Smurk-<version>.dmg
./build.sh --fresh   # re-download the newest yt-dlp and rebuild FFmpeg first
```

## Project layout

| Path | What |
| --- | --- |
| `Sources/Smurk/App` | App entry point, menu bar popover, app state |
| `Sources/Smurk/Models` | What a link is, a download and its progress, saved settings |
| `Sources/Smurk/Services` | Running yt-dlp, quick previews, tool updates, slimming, notifications |
| `Sources/Smurk/Views` | The panel, the Settings window and shared controls |
| `Sources/Smurk/Debug` | Debug-only screenshots and end-to-end test (not in release builds) |
| `Sources/JSRunner` | Runs yt-dlp's YouTube challenge solver on macOS's JavaScriptCore (speaks QuickJS's command line) |
| `scripts/build-ffmpeg.sh` | Builds the slim FFmpeg/FFprobe, sharing one set of libraries (LAME for MP3, libopus for Opus) |
| `scripts/fetch-tools.sh` | Downloads yt-dlp and assembles `build/Tools` |
| `scripts/slim-tools/` | Build-time runner for `Slimmer.swift` (Apple Silicon only, no duplicate files, no debug symbols) |
| `scripts/make-icon.swift` | Draws the app icon |

Tool updates are saved to `~/Library/Application Support/Smurk/Updates` and slimmed the same way as
the built-in copies (yt-dlp: 124 MB download → 46 MB). Files an update shares with the built-in copy become
hard links to it, so a yt-dlp update usually takes only ~10 MB of extra space.

## Automation

| Workflow | What |
| --- | --- |
| `.github/workflows/ffmpeg.yml` | Daily, and when `build-ffmpeg.sh` changes: when FFmpeg has a new release, builds the slim FFmpeg/FFprobe and publishes it to the [`ffmpeg` release](https://github.com/madebykunal/Smurk/releases/tag/ffmpeg). Smurk’s in-app FFmpeg update downloads from there (~6 MB). |
| `.github/workflows/auto-release.yml` | Daily, after the FFmpeg workflow: when yt-dlp or the slim FFmpeg/FFprobe has a newer version than the latest release ships, tags the next patch version (e.g. `v1.6.1`) and publishes it. YouTube's JavaScript runs on macOS's own engine, which macOS updates. |
| `.github/workflows/release.yml` | Push a tag like `v1.6.0` → builds Smurk and attaches `Smurk-1.6.0.dmg`, its SHA-256 and `tools.txt` (the yt-dlp and FFmpeg versions inside) to a release. |

## Testing (debug build)

```sh
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
swiftc -Onone -D DEBUG -sdk $SDK -target arm64-apple-macos26.0 -swift-version 6 \
  -default-isolation MainActor -parse-as-library Sources/Smurk/**/*.swift -o build/Smurk.app/Contents/MacOS/Smurk
codesign -f -s - build/Smurk.app
SMURK_SNAPSHOT=/tmp/shots build/Smurk.app/Contents/MacOS/Smurk                        # panel + Settings screenshots
SMURK_TEST_URL=<link> [SMURK_TEST_AUDIO=1] build/Smurk.app/Contents/MacOS/Smurk       # real download
```
