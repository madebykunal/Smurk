# Smurk

A tiny macOS menu bar app for downloading videos and music. Paste a link (or grab it from your
browser tab), pick **Video** or **Audio (MP3)**, hit **Download**. Works with single videos and playlists.

- Native Swift 6 + SwiftUI (`MenuBarExtra`, Observation, Liquid Glass), macOS 26+, Apple Silicon
- Ships with yt-dlp, a slim FFmpeg/FFprobe (built from source, 12 MB) and Deno, which run straight from
  inside the app. **Settings → Built-in tools** updates them; automatic updates run once a day via
  `NSBackgroundActivityScheduler`. Updates go to `~/Library/Application Support/Smurk/Updates`.

## Download

Grab the latest `Smurk-<version>.dmg` from [Releases](https://github.com/madebykunal/Smurk/releases/latest),
open it and drag Smurk to Applications. The app isn’t notarized, so the first time macOS blocks it: open **System Settings → Privacy & Security** and click **Open Anyway**.

## Build

Only the Xcode Command Line Tools are needed.

```sh
./build.sh           # → dist/Smurk-<version>.dmg
./build.sh --fresh   # re-download the newest yt-dlp / FFmpeg / Deno first
```

| Path | What |
| --- | --- |
| `Sources/Smurk/` | App source |
| `scripts/fetch-tools.sh` | Downloads yt-dlp + Deno, assembles `build/Tools` |
| `scripts/build-ffmpeg.sh` | Builds the slim static FFmpeg/FFprobe (with LAME for MP3) |
| `scripts/make-icon.swift` | Draws the app icon |

## Automation

| Workflow | What |
| --- | --- |
| `.github/workflows/ffmpeg.yml` | Daily: when FFmpeg has a new release, builds the slim FFmpeg/FFprobe and publishes it to the [`ffmpeg` release](https://github.com/madebykunal/Smurk/releases/tag/ffmpeg). Smurk's in-app FFmpeg update downloads from there (~5 MB). |
| `.github/workflows/release.yml` | Push a tag like `v1.3.0` → builds Smurk and attaches `Smurk-1.3.0.dmg` to a release. |
