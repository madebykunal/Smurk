#!/bin/zsh
# Prepares build/Tools, which ships inside Smurk.app/Contents/Resources/Tools:
#   yt-dlp/   latest yt-dlp (slimmed: Apple Silicon only, one copy of Python)
#   ffmpeg/   slim FFmpeg + FFprobe built by build-ffmpeg.sh
#   deno/     latest Deno (needed for YouTube)
set -euo pipefail

ROOT="${0:A:h:h}"
SDK="${SDK:-$(xcrun --show-sdk-path)}"
WORK="$ROOT/build/tools-download"
OUT="$ROOT/build/Tools"

if [[ -x "$OUT/yt-dlp/yt-dlp_macos" && "${1:-}" != "--force" ]]; then
  echo "Tools already prepared (use --force to refresh)."
  exit 0
fi

"$ROOT/scripts/build-ffmpeg.sh" ${1:+--force}

rm -rf "$WORK" "$OUT" && mkdir -p "$WORK" "$OUT/yt-dlp" "$OUT/ffmpeg" "$OUT/deno"
cd "$WORK"

echo "Downloading yt-dlp and Deno…"
# Pin the latest versions first, so each archive and its checksum come from the same release.
YTDLP_TAG=$(curl -fsSIL -o /dev/null -w '%{url_effective}' https://github.com/yt-dlp/yt-dlp/releases/latest | sed 's#.*/##')
DENO_TAG=$(curl -fsSIL -o /dev/null -w '%{url_effective}' https://github.com/denoland/deno/releases/latest | sed 's#.*/##')
YTDLP_URL="https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_TAG"
DENO_URL="https://github.com/denoland/deno/releases/download/$DENO_TAG"
curl -fsSL -o yt-dlp_macos.zip "$YTDLP_URL/yt-dlp_macos.zip" &
curl -fsSL -o SHA2-256SUMS "$YTDLP_URL/SHA2-256SUMS" &
curl -fsSL -o deno-aarch64-apple-darwin.zip "$DENO_URL/deno-aarch64-apple-darwin.zip" &
curl -fsSL -o deno.sha256sum "$DENO_URL/deno-aarch64-apple-darwin.zip.sha256sum" &
wait
grep ' yt-dlp_macos.zip$' SHA2-256SUMS | shasum -a 256 -c -
grep ' deno-aarch64-apple-darwin.zip$' deno.sha256sum | shasum -a 256 -c -

ditto -x -k yt-dlp_macos.zip "$OUT/yt-dlp"
ditto -x -k deno-aarch64-apple-darwin.zip "$OUT/deno"
cp "$ROOT/build/ffmpeg-slim/ffmpeg" "$ROOT/build/ffmpeg-slim/ffprobe" "$OUT/ffmpeg/"

# yt-dlp ships for Intel + Apple Silicon with four copies of Python; keep one, Apple Silicon only.
# (Same code the app runs on updates: Sources/Smurk/Services/Slimmer.swift.)
echo "Slimming yt-dlp…"
swiftc -O -sdk "$SDK" -target arm64-apple-macos26.0 -swift-version 6 \
  "$ROOT/Sources/Smurk/Services/Slimmer.swift" "$ROOT/scripts/slim-tools/main.swift" -o "$WORK/slim-tools"
"$WORK/slim-tools" "$OUT/yt-dlp"
chmod +x "$OUT/yt-dlp/yt-dlp_macos" "$OUT/deno/deno" "$OUT/ffmpeg/ffmpeg" "$OUT/ffmpeg/ffprobe"
cd "$ROOT" && rm -rf "$WORK"

"$OUT/yt-dlp/yt-dlp_macos" --version
"$OUT/ffmpeg/ffmpeg" -hide_banner -version | head -1
"$OUT/deno/deno" --version | head -1
du -sh "$OUT"/*
