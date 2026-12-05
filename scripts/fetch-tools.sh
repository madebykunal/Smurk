#!/bin/zsh
# Prepares build/Tools, which ships inside Smurk.app/Contents/Resources/Tools:
#   yt-dlp/   latest yt-dlp (slimmed to Apple Silicon)
#   ffmpeg/   slim FFmpeg + FFprobe built by build-ffmpeg.sh
#   deno/     latest Deno (needed for YouTube)
set -euo pipefail

ROOT="${0:A:h:h}"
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
curl -fsSL -o ytdlp.zip https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos.zip &
curl -fsSL -o deno.zip  https://github.com/denoland/deno/releases/latest/download/deno-aarch64-apple-darwin.zip &
wait

ditto -x -k ytdlp.zip "$OUT/yt-dlp"
ditto -x -k deno.zip  "$OUT/deno"
cp "$ROOT/build/ffmpeg-slim/ffmpeg" "$ROOT/build/ffmpeg-slim/ffprobe" "$OUT/ffmpeg/"

# yt-dlp is a universal (Intel + Apple Silicon) build; keep only Apple Silicon.
echo "Slimming yt-dlp…"
find "$OUT/yt-dlp" -type f | while read -r f; do
  archs=$(lipo -archs "$f" 2>/dev/null || true)
  if [[ "$archs" == *x86_64* && "$archs" == *arm64* ]]; then
    lipo -thin arm64 "$f" -o "$f.thin" && mv "$f.thin" "$f"
    codesign -f -s - "$f" 2>/dev/null || true
  fi
done
chmod +x "$OUT/yt-dlp/yt-dlp_macos" "$OUT/deno/deno" "$OUT/ffmpeg/ffmpeg" "$OUT/ffmpeg/ffprobe"
cd "$ROOT" && rm -rf "$WORK"

"$OUT/yt-dlp/yt-dlp_macos" --version
"$OUT/ffmpeg/ffmpeg" -hide_banner -version | head -1
"$OUT/deno/deno" --version | head -1
du -sh "$OUT"/*
