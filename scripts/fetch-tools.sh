#!/bin/zsh
# Prepares build/Tools, which ships inside Smurk.app/Contents/Resources/Tools:
#   yt-dlp/   latest yt-dlp (slimmed: Apple Silicon only, one copy of Python, no debugging symbols)
#   ffmpeg/   slim FFmpeg + FFprobe built by build-ffmpeg.sh
# (YouTube's JavaScript runs on macOS's own engine: Sources/JSRunner, built by build.sh.)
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

rm -rf "$WORK" "$OUT" && mkdir -p "$WORK" "$OUT/yt-dlp" "$OUT/ffmpeg"
cd "$WORK"

echo "Downloading yt-dlp…"
# Pin the latest version first, so the archive and its checksum come from the same release.
YTDLP_TAG=$(curl -fsSIL -o /dev/null -w '%{url_effective}' https://github.com/yt-dlp/yt-dlp/releases/latest | sed 's#.*/##')
YTDLP_URL="https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_TAG"
curl -fsSL -o yt-dlp_macos.zip "$YTDLP_URL/yt-dlp_macos.zip" &
curl -fsSL -o SHA2-256SUMS "$YTDLP_URL/SHA2-256SUMS" &
wait
grep ' yt-dlp_macos.zip$' SHA2-256SUMS | shasum -a 256 -c -

ditto -x -k yt-dlp_macos.zip "$OUT/yt-dlp"
cp "$ROOT"/build/ffmpeg-slim/* "$OUT/ffmpeg/"

# yt-dlp ships for Intel + Apple Silicon with four copies of Python; keep one, Apple Silicon only.
# (Same code the app runs on updates: Sources/Smurk/Services/Slimmer.swift.)
echo "Slimming yt-dlp…"
swiftc -O -sdk "$SDK" -target arm64-apple-macos26.0 -swift-version 6 \
  "$ROOT/Sources/Smurk/Services/Slimmer.swift" "$ROOT/scripts/slim-tools/main.swift" -o "$WORK/slim-tools"
"$WORK/slim-tools" "$OUT/yt-dlp"
chmod +x "$OUT/yt-dlp/yt-dlp_macos" "$OUT/ffmpeg/ffmpeg" "$OUT/ffmpeg/ffprobe"
cd "$ROOT" && rm -rf "$WORK"

"$OUT/yt-dlp/yt-dlp_macos" --version
"$OUT/ffmpeg/ffmpeg" -hide_banner -version | head -1
du -sh "$OUT"/*
