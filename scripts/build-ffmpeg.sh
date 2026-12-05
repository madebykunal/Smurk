#!/bin/zsh
# Builds a slim, static FFmpeg + FFprobe containing only what Smurk needs:
# joining video & audio, MP3 conversion (LAME) and cover-art handling.
# Output: build/ffmpeg-slim/{ffmpeg,ffprobe}
set -euo pipefail

FFMPEG_VERSION="${FFMPEG_VERSION:-9.1}"
LAME_VERSION="3.100"
ROOT="${0:A:h:h}"
WORK="$ROOT/build/ffmpeg-work"
OUT="$ROOT/build/ffmpeg-slim"
MIN="-mmacosx-version-min=26.0"
JOBS=$(sysctl -n hw.ncpu)

if [[ -x "$OUT/ffmpeg" && -x "$OUT/ffprobe" && "${1:-}" != "--force" ]]; then
  echo "Slim FFmpeg already built."
  exit 0
fi

rm -rf "$WORK" && mkdir -p "$WORK/src" "$WORK/prefix" "$OUT"
cd "$WORK/src"

echo "Downloading sources…"
curl -fsSL -o lame.tar.gz "https://downloads.sourceforge.net/project/lame/lame/$LAME_VERSION/lame-$LAME_VERSION.tar.gz"
curl -fsSL -o ffmpeg.tar.xz "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
tar xzf lame.tar.gz
tar xJf ffmpeg.tar.xz

echo "Building LAME…"
cd "$WORK/src/lame-$LAME_VERSION"
# LAME 3.100 lists a symbol that no longer exists; drop it so the build links cleanly.
sed -i '' '/lame_init_old/d' include/libmp3lame.sym
CFLAGS="-O2 $MIN" ./configure --prefix="$WORK/prefix" --host=aarch64-apple-darwin \
  --disable-shared --enable-static --disable-frontend --disable-decoder --disable-dependency-tracking >/dev/null
make -j"$JOBS" >/dev/null
make install >/dev/null

echo "Building FFmpeg $FFMPEG_VERSION…"
cd "$WORK/src/ffmpeg-$FFMPEG_VERSION"
./configure \
  --prefix="$WORK/prefix" \
  --cc=clang \
  --arch=arm64 \
  --extra-cflags="-I$WORK/prefix/include $MIN" \
  --extra-ldflags="-L$WORK/prefix/lib $MIN" \
  --enable-static --disable-shared \
  --disable-debug --disable-doc --disable-ffplay \
  --disable-autodetect --enable-zlib \
  --disable-network \
  --enable-small --enable-lto \
  --disable-everything \
  --enable-libmp3lame \
  --enable-protocol=file,pipe \
  --enable-demuxers \
  --enable-parsers \
  --enable-bsfs \
  --enable-muxer=mp4,mov,ipod,matroska,webm,mp3,ogg,opus,adts,flac,wav,image2,mjpeg,null,mpegts,ffmetadata \
  --enable-decoder=aac,aac_latm,mp3,mp3float,mp2,opus,vorbis,flac,alac,ac3,eac3,pcm_s16le,pcm_s24le,pcm_f32le,mjpeg,png,webp,vp8,vp9,h264,hevc,bmp \
  --enable-encoder=libmp3lame,aac,mjpeg,png \
  --enable-filter=aresample,aformat,anull,null,scale,format,crop,copy,pad \
  --enable-swscale --enable-swresample >/dev/null
make -j"$JOBS" >/dev/null

cp ffmpeg ffprobe "$OUT/"
strip "$OUT/ffmpeg" "$OUT/ffprobe"
codesign -f -s - "$OUT/ffmpeg" "$OUT/ffprobe"
ls -lh "$OUT"
"$OUT/ffmpeg" -hide_banner -version | head -1
