#!/usr/bin/env bash
# Makes everything people download from the Odin version, into ../dist/:  ./package.sh [flatpak] [appimage] [windows]
# Windows gives two: the Store package, and the PortableApps.com one as .paf.exe and as a folder that is ready to use.
#   APPIMAGETOOL, APPIMAGE_RUNTIME, LLVM_MINGW, ODIN: paths of the build tools.
set -euo pipefail
cd "$(dirname "$0")"
../credit/seal.py check
id=io.github.hojokaiser.AudioBookStudio
export VERSION=${VERSION:-$(date +%Y.%m.%d.%H.%M)}
cache=${XDG_CACHE_HOME:-$HOME/.cache}/audio-book-studio-build
tools=$(realpath -m ../../../Luma/LumaCast/LumaCast-Build/appimage-tools)   # borrowed from LumaCast
P=$PWD D=$(cd .. && pwd)/dist
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p "$D" "$cache"
[ $# -gt 0 ] || set -- windows flatpak appimage

desktop() { sed 's/;GTK;/;/' ../packaging/$id.desktop > "$1"; }

flatpak() {
    local app=$W/app
    command flatpak build-init "$app" $id org.freedesktop.Sdk org.freedesktop.Platform 26.08
    mkdir -p "$app/files/lib"; cp -r bin "$app/files/lib/audio-book-studio"
    mkdir -p "$app/files/share/licenses/$id"; cp ../licenses/* ../NOTICE "$app/files/share/licenses/$id/"
    mkdir -p "$app/files/bin"; ln -s ../lib/audio-book-studio/audio-book-studio "$app/files/bin/audio-book-studio"
    install -Dm644 ../packaging/$id.svg -t "$app/files/share/icons/hicolor/scalable/apps"
    mkdir -p "$app/files/share/applications"; desktop "$app/files/share/applications/$id.desktop"
    # host files: the book is written next to its final place, which the file portal does not allow
    command flatpak build-finish "$app" --command=audio-book-studio --share=ipc --share=network --socket=wayland --socket=fallback-x11 \
        --device=dri --socket=pulseaudio --filesystem=host
    command flatpak build "$app" sh -c 'audio-book-studio --version && ffmpeg -version > /dev/null && ffprobe -version > /dev/null && curl --version > /dev/null'
    command flatpak build-export "$W/repo" "$app" stable
    command flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo "$W/repo" "$D/AudioBookStudio-$VERSION.flatpak" $id stable
}

appimage() { # also leaves its folder in the cache, for tests
    local app=$cache/OdinAppDir
    rm -rf "$app"; mkdir -p "$app"
    cp packaging/collect.sh "$cache/collect-odin.sh"
    command flatpak run --user --no-documents-portal --filesystem="$cache" --command=bash org.freedesktop.Platform//26.08 "$cache/collect-odin.sh" "$app"
    cp -r bin/. "$app/bin/"
    mkdir -p "$app/share/licenses/audio-book-studio"; cp ../licenses/* ../NOTICE "$app/share/licenses/audio-book-studio/"
    python3 tools/release.py tools linux "$app/bin/parts/ffmpeg" "$("$app/bin/parts/ffmpeg/bin/ffmpeg" -version | sed -n '1s/ffmpeg version n*\([0-9.]*\).*/\1/p')"
    rm -rf build/linux/ffmpeg; cp -r "$app/bin/parts/ffmpeg" build/linux/ffmpeg
    install -m755 packaging/AppRun "$app/"
    install -m644 ../packaging/$id.svg "$app/"; desktop "$app/$id.desktop"
    ARCH=x86_64 "${APPIMAGETOOL:-$tools/appimagetool}" --appimage-extract-and-run --no-appstream --comp zstd \
        --mksquashfs-opt -Xcompression-level --mksquashfs-opt 19 --runtime-file "${APPIMAGE_RUNTIME:-$tools/runtime-x86_64}" \
        "$app" "$D/AudioBookStudio-$VERSION-linux-x86_64.AppImage" > "$W/log" 2>&1 || { tail -20 "$W/log"; exit 1; }
}

windows() {
    local app=$cache/odin-app/AudioBookStudio
    [ -d "$cache/root" ] || python3 ../packaging/windows/fetch.py "$cache"
    python3 tools/split.py windows --record
    cp build/windows/AudioBookStudio.exe "$W/"
    mkdir -p "$cache/odin-app"
    python3 packaging/collect_windows.py "$cache/root/ucrt64" "$W/AudioBookStudio.exe" build/windows/parts "$app"
    python3 tools/release.py tools windows "$app/parts/ffmpeg" "$(sed -n 's/^ffmpeg \([0-9.]*\).*/\1/p' "$cache/packages.txt")"
    rm -rf build/windows/ffmpeg; cp -r "$app/parts/ffmpeg" build/windows/ffmpeg
    cp update.json "$app/"; echo "$VERSION" > "$app/version"
    mkdir -p "$app/licenses/audio-book-studio"; cp ../licenses/* ../NOTICE "$app/licenses/audio-book-studio/"
    python3 ../packaging/windows/msix.py pack "$app" "$VERSION" "$D/AudioBookStudio-$VERSION-store.msix"
    python3 packaging/portableapps/make.py "$app" "$VERSION" "$D"
}

# the parts first, then everything that only copies files, side by side
RECORD=--record ./build.sh
pids=()
for x in "$@"; do "$x" & pids+=($!); done
bad=0
for p in "${pids[@]}"; do wait "$p" || bad=1; done
exit $bad
