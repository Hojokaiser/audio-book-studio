#!/bin/bash
# Runs INSIDE the GNOME runtime (org.gnome.Platform 50): copies Python, GTK, GStreamer, FFmpeg and
# every library they need, down to glibc.   collect.sh <AppDir>
set -euo pipefail
out=$1 L=/usr/lib/x86_64-linux-gnu
mkdir -p "$out"/{bin,tools,etc/fonts,lib/girepository-1.0,lib/gstreamer-1.0,lib/gio-none,share/glib-2.0/schemas,share/icons,share/fonts}
py=$(python3 -c 'import sys; print(f"python{sys.version_info[0]}.{sys.version_info[1]}")')
cp -L /usr/bin/$py "$out/bin/python3"
cp -L /usr/bin/ffmpeg /usr/bin/ffprobe "$out/bin/"
for t in ffmpeg ffprobe; do
    printf '#!/bin/sh\nexec "$APPDIR/lib/ld-linux-x86-64.so.2" --inhibit-cache --library-path "$APPDIR/lib" "$APPDIR/bin/%s" "$@"\n' $t > "$out/tools/$t"
    chmod 755 "$out/tools/$t"
done
cp -rL /usr/lib/$py "$out/lib/$py"
(cd "$out/lib/$py" && rm -rf test idlelib ensurepip tkinter turtledemo lib2to3 pydoc_data config-* && find . -name __pycache__ -prune -exec rm -r {} + &&
    cd site-packages && find . -mindepth 1 -maxdepth 1 ! -name gi ! -name cairo -exec rm -rf {} +)
for p in coreelements playback typefindfunctions audioconvert audioresample audioparsers autodetect pulseaudio volume pbtypes \
    isomp4 matroska ogg opus opusparse vorbis flac mpg123 libav wavparse id3demux apetag aiff asf; do
    cp -L $L/gstreamer-1.0/libgst$p.so "$out/lib/gstreamer-1.0/"
done
# the introspection files the app loads, and the libraries they stand for
python3 - "$out/lib/girepository-1.0" <<'P' > /tmp/libs
import os, re, shutil, sys, gi
for n, v in (("Gtk", "4.0"), ("Adw", "1"), ("Gst", "1.0")):
    gi.require_version(n, v)
from gi.repository import Adw, Gdk, Gio, GLib, GObject, Graphene, Gsk, Gst, Gtk, Pango
R = gi.Repository.get_default()
for n in R.get_loaded_namespaces():
    p = R.get_typelib_path(n)
    if p and os.path.exists(p):
        shutil.copy(p, sys.argv[1])
        with open(p, "rb") as f:
            print(*{x.decode() for x in re.findall(rb"lib[\w.+-]+\.so[.\d]*", f.read())}, sep="\n")
P
# loaded on demand, so ldd cannot see them: window system, sound, and SDL3 for FFmpeg
extras=$(for l in $(sort -u /tmp/libs) libwayland-client.so.0 libwayland-cursor.so.0 libwayland-egl.so.1 libX11.so.6 libXcursor.so.1 libXi.so.6 libXrandr.so.2 libXinerama.so.1 libXdamage.so.1 libpulse.so.0 libSDL3.so.0; do ls $L/$l 2>/dev/null || true; done)
{ for f in "$out"/bin/* "$out"/lib/gstreamer-1.0/*.so $(find "$out/lib/$py" -name '*.so') $extras; do
    ldd "$f" 2>/dev/null | awk '/=> \//{print $3}'
done; printf '%s\n' $extras; } | sort -u | while read -r lib; do cp -Ln "$lib" "$out/lib/"; done
cp -L /lib64/ld-linux-x86-64.so.2 "$out/lib/"
cp /usr/share/glib-2.0/schemas/org.gtk.gtk4.* "$out/share/glib-2.0/schemas/"
glib-compile-schemas "$out/share/glib-2.0/schemas" 2>/dev/null || cp /usr/share/glib-2.0/schemas/gschemas.compiled "$out/share/glib-2.0/schemas/"
cp -rL /usr/share/icons/Adwaita /usr/share/icons/hicolor "$out/share/icons/"
rm -rf "$out/share/icons/Adwaita/cursors"
cp -rL /usr/share/X11/xkb "$out/share/xkb"
cp -rL /usr/share/X11/locale "$out/share/x11-locale"
cp -rL /usr/share/fonts/Adwaita /usr/share/fonts/dejavu "$out/share/fonts/"
cp -rL /etc/fonts/conf.d "$out/etc/fonts/"
cat > "$out/etc/fonts/fonts.conf" <<'C'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <dir prefix="relative">../../share/fonts</dir>
  <dir>/usr/share/fonts</dir>
  <dir prefix="xdg">fonts</dir>
  <cachedir prefix="xdg">audio-book-studio/fontconfig</cachedir>
  <include ignore_missing="yes">conf.d</include>
</fontconfig>
C
# licences of what is inside
mkdir -p "$out/share/licenses"
cp -rL /usr/share/licenses/. "$out/share/licenses/" 2>/dev/null || true
