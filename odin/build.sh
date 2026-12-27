#!/bin/sh
# Builds the Odin version inside the Flatpak SDK, which brings clang, SDL3, FFmpeg and curl.
#   ./build.sh          the start program and all parts, in bin/: what people get
#   ./build.sh run      build and start it
# Only parts that changed are compiled again. JOBS=4 sets how many at once.
set -e
cd "$(dirname "$0")"
export ODIN=${ODIN:-$(realpath -m ../../../../tools/odin/odin)}
[ -x "$ODIN" ] || { echo "Odin compiler not found: $ODIN  (set ODIN=/path/to/odin)"; exit 1; }
VERSION=${VERSION:-$(date +%Y.%m.%d.%H.%M)}
SDK=org.freedesktop.Sdk//26.08
mkdir -p bin
python3 tools/split.py linux $RECORD
rm -f bin/audio-book-studio; cp build/linux/audio-book-studio bin/; echo "$VERSION" > bin/version
rm -rf bin/parts; cp -r build/linux/parts bin/parts; cp update.json bin/
[ "$1" = run ] || exit 0
shift
exec flatpak run --user --no-documents-portal --filesystem=home --filesystem=/run/media --socket=wayland --socket=fallback-x11 \
  --socket=pulseaudio --device=dri --share=ipc --share=network --command="$PWD/bin/audio-book-studio" $SDK "$@"
