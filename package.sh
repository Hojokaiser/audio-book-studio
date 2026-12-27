#!/usr/bin/env bash
# Makes everything people download, into dist/:  ./package.sh [flatpak] [appimage] [windows]
#   AudioBookStudio-<version>.flatpak
#   AudioBookStudio-<version>-linux-x86_64.AppImage   one file, nothing to install
#   (the portable Windows version is a PortableApps.com .paf.exe and comes from odin/package.sh)
#   AudioBookStudio-<version>-store.msix              for the Microsoft Store, see packaging/windows/README.md
# The version is the time of the build. fdkaac and exhale are in none of them: users bring their own.
#   APPIMAGETOOL, APPIMAGE_RUNTIME, LLVM_MINGW: paths of the build tools.
set -euo pipefail
cd "$(dirname "$0")"
id=io.github.hojokaiser.AudioBookStudio
V=${VERSION:-$(date +%Y.%m.%d.%H.%M)}
cache=${XDG_CACHE_HOME:-$HOME/.cache}/audio-book-studio-build
tools=$(realpath -m ../../Luma/LumaCast/LumaCast-Build/appimage-tools)   # borrowed from LumaCast
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p dist "$cache"
credit/seal.py check
[ $# -gt 0 ] || set -- flatpak appimage windows

program() { # the app and mutagen (plain Python, so this PC's copy works everywhere), in $1
    mkdir -p "$1"
    cp -r audiobookstudio "$(python3 -c 'import mutagen, os; print(os.path.dirname(mutagen.__file__))')" "$1/"
    mkdir -p "$1/credit"; cp credit/credit.txt credit/credit.key NOTICE "$1/credit/"
    find "$1" -name __pycache__ -prune -exec rm -r {} +
}

flatpak() {
    local app=$W/app d=$W/app/files/share/audio-book-studio
    command flatpak build-init "$app" $id org.gnome.Platform org.gnome.Platform 50
    program "$d"
    cp audio-book-studio "$d/"
    mkdir -p "$app/files/bin"
    ln -s ../share/audio-book-studio/audio-book-studio "$app/files/bin/audio-book-studio"
    install -Dm644 packaging/$id.svg -t "$app/files/share/icons/hicolor/scalable/apps"
    install -Dm644 packaging/$id.desktop -t "$app/files/share/applications"
    # host files: the book is written next to its final place, which the file portal does not allow
    command flatpak build-finish "$app" --command=audio-book-studio --share=ipc --share=network --socket=wayland --socket=fallback-x11 \
        --device=dri --socket=pulseaudio --filesystem=host
    # the packaged program with the runtime's own Python, GTK, FFmpeg and GStreamer
    command flatpak build "$app" env PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=/app/share/audio-book-studio python3 -c '
import mutagen, shutil
from audiobookstudio import app
from audiobookstudio.ui import player
assert mutagen.__file__.startswith("/app/") and player.Gst and shutil.which("ffmpeg") and shutil.which("ffprobe")'
    command flatpak build-export "$W/repo" "$app" stable
    command flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
        "$W/repo" "dist/AudioBookStudio-$V.flatpak" $id stable
}

appimage() {
    local app=$cache/AppDir
    rm -rf "$app"; mkdir -p "$app"
    cp packaging/appimage/collect.sh "$cache/"
    command flatpak run --no-documents-portal --filesystem="$cache" --command=bash org.gnome.Platform//50 "$cache/collect.sh" "$app"
    program "$app/app"
    cp audio-book-studio "$app/app/start.py"
    install -m755 packaging/appimage/AppRun "$app/"
    install -m644 packaging/$id.svg packaging/$id.desktop "$app/"
    ARCH=x86_64 "${APPIMAGETOOL:-$tools/appimagetool}" --appimage-extract-and-run --no-appstream --comp zstd \
        --mksquashfs-opt -Xcompression-level --mksquashfs-opt 19 --runtime-file "${APPIMAGE_RUNTIME:-$tools/runtime-x86_64}" \
        "$app" "dist/AudioBookStudio-$V-linux-x86_64.AppImage" > "$W/log" 2>&1 || { tail -20 "$W/log"; exit 1; }
}

windows() {
    [ -d "$cache/root" ] || python3 packaging/windows/fetch.py "$cache"      # delete the cache folder to get newer versions
    python3 packaging/windows/collect.py "$cache/root/ucrt64" "$cache/AudioBookStudio" "${LLVM_MINGW:-$HOME/.cache/audiodeck-build/llvm-mingw/bin}"
    python3 packaging/windows/msix.py pack "$cache/AudioBookStudio" "$V" "dist/AudioBookStudio-$V-store.msix"
    cp README.md "$cache/AudioBookStudio/"
}

for x in "$@"; do "$x"; done
