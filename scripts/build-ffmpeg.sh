#!/bin/zsh
# Builds a slim FFmpeg + FFprobe containing only what Smurk needs:
# joining video & audio, audio conversion (MP3 via LAME, Opus via libopus, AAC, FLAC,
# ALAC, WAV) and cover-art handling.
# FFmpeg and FFprobe share one copy of the FFmpeg libraries (next to them in the same
# folder), instead of each carrying its own: about 6 MB instead of 12.
# Output: build/ffmpeg-slim/{ffmpeg,ffprobe,lib*.dylib}
set -euo pipefail

FFMPEG_VERSION="${FFMPEG_VERSION:-9.1}"
LAME_VERSION="3.100"
LAME_SHA256="ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e"
OPUS_VERSION="1.5.2"
OPUS_SHA256="65c1d2f78b9f2fb20082c38cbe47c951ad5839345876e46941612ee87f9a7ce1"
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
curl -fsSL -o opus.tar.gz "https://downloads.xiph.org/releases/opus/opus-$OPUS_VERSION.tar.gz"
curl -fsSL -o ffmpeg.tar.xz "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
echo "$LAME_SHA256  lame.tar.gz" | shasum -a 256 -c -
echo "$OPUS_SHA256  opus.tar.gz" | shasum -a 256 -c -
tar xzf lame.tar.gz
tar xzf opus.tar.gz
tar xJf ffmpeg.tar.xz

echo "Building LAME…"
cd "$WORK/src/lame-$LAME_VERSION"
# LAME 3.100 lists a symbol that no longer exists; drop it so the build links cleanly.
sed -i '' '/lame_init_old/d' include/libmp3lame.sym
CFLAGS="-O2 $MIN" ./configure --prefix="$WORK/prefix" --host=aarch64-apple-darwin \
  --disable-shared --enable-static --disable-frontend --disable-decoder --disable-dependency-tracking >/dev/null
make -j"$JOBS" >/dev/null
make install >/dev/null

echo "Building Opus…"
cd "$WORK/src/opus-$OPUS_VERSION"
CFLAGS="-O2 $MIN" ./configure --prefix="$WORK/prefix" --host=aarch64-apple-darwin \
  --disable-shared --enable-static --disable-doc --disable-extra-programs --disable-dependency-tracking >/dev/null
make -j"$JOBS" >/dev/null
make install >/dev/null

# FFmpeg finds libopus through pkg-config. Without one installed (only the Command Line
# Tools), a tiny stand-in answers for opus from the prefix above.
export PKG_CONFIG_PATH="$WORK/prefix/lib/pkgconfig"
PKG_CONFIG="$(command -v pkg-config || true)"
if [[ -z "$PKG_CONFIG" ]]; then
  PKG_CONFIG="$WORK/pkg-config"
  cat > "$PKG_CONFIG" <<SHIM
#!/bin/sh
for arg; do
  case "\$arg" in
    --version|--modversion) echo "$OPUS_VERSION"; exit 0 ;;
    --cflags) echo "-I$WORK/prefix/include/opus"; exit 0 ;;
    --libs) echo "-L$WORK/prefix/lib -lopus"; exit 0 ;;
    --variable=includedir) echo "$WORK/prefix/include"; exit 0 ;;
  esac
done
case "\$*" in *opus*) exit 0 ;; *) exit 1 ;; esac
SHIM
  chmod +x "$PKG_CONFIG"
fi

echo "Building FFmpeg $FFMPEG_VERSION…"
# Video is only ever copied (joined with audio, or moved from MPEG-TS into MP4), never decoded,
# so there are no video decoders: the parsers read what's needed. Audio and cover-art decoders stay.
cd "$WORK/src/ffmpeg-$FFMPEG_VERSION"
./configure \
  --prefix="$WORK/prefix" \
  --cc=clang \
  --pkg-config="$PKG_CONFIG" --pkg-config-flags=--static \
  --arch=arm64 \
  --extra-cflags="-I$WORK/prefix/include $MIN" \
  --extra-ldflags="-L$WORK/prefix/lib $MIN" \
  --enable-shared --disable-static --install-name-dir=@executable_path \
  --disable-avdevice \
  --disable-debug --disable-doc --disable-ffplay \
  --disable-autodetect --enable-zlib \
  --disable-network \
  --enable-small --enable-lto \
  --disable-everything \
  --enable-libmp3lame --enable-libopus \
  --enable-protocol=file,pipe \
  --enable-demuxers \
  --enable-parsers \
  --enable-bsfs \
  --enable-muxer=mp4,mov,ipod,matroska,webm,mp3,ogg,opus,adts,flac,wav,image2,mjpeg,null,mpegts,ffmetadata \
  --enable-decoder=aac,aac_latm,mp3,mp3float,mp2,opus,vorbis,flac,alac,ac3,eac3,pcm_s16le,pcm_s24le,pcm_f32le,mjpeg,png,webp,bmp \
  --enable-encoder=libmp3lame,libopus,aac,flac,alac,pcm_s16le,mjpeg,png \
  --enable-filter=aresample,aformat,anull,null,scale,format,crop,copy,pad \
  --enable-swscale --enable-swresample >/dev/null
make -j"$JOBS" >/dev/null

rm -rf "$OUT" && mkdir -p "$OUT"
cp ffmpeg ffprobe "$OUT/"
# The libraries the two programs load from @executable_path (e.g. libavcodec.62.dylib).
for lib in $(otool -L ffmpeg ffprobe | awk '/@executable_path\// {sub("@executable_path/", "", $1); print $1}' | sort -u); do
  cp -L "$(find . -name "$lib" -maxdepth 2 | head -1)" "$OUT/$lib"
done
strip "$OUT/ffmpeg" "$OUT/ffprobe"
strip -x "$OUT"/*.dylib
codesign -f -s - "$OUT"/*
ls -lh "$OUT"
"$OUT/ffmpeg" -hide_banner -version | head -1
