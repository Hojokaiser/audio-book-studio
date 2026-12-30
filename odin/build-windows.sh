#!/bin/sh
# Builds for Windows on Linux.
#   ./build-windows.sh prepare                once before the others
#   ./build-windows.sh part <source> <out.dll>
#   ./build-windows.sh start <out.exe>        the start program
# Odin makes the object files; llvm-mingw compiles the stb parts and links. SDL3.dll comes from the MSYS2 packages
# that ../packaging/windows/fetch.py unpacks.
set -e
cd "$(dirname "$0")"
ODIN=${ODIN:-$(realpath -m ../../../../tools/odin/odin)}
O=$(dirname "$ODIN")
cache=${XDG_CACHE_HOME:-$HOME/.cache}/audio-book-studio-build
M=${LLVM_MINGW:-$HOME/.cache/audiodeck-build/llvm-mingw/bin}/x86_64-w64-mingw32
W=$cache/odin-win R=$cache/odin-win/root

object() { # object <source> <out.obj> [options]
  src=$1 obj=$2; shift 2
  flatpak run --user --no-documents-portal --filesystem="$PWD" --filesystem="$(realpath ../credit)" --filesystem="$O" --filesystem="$cache" --env=ODIN_ROOT="$R/" \
    --command=sh org.freedesktop.Sdk//26.08 -c "export PATH=/usr/lib/sdk/llvm22/bin:\$PATH
    $ODIN build $src -target:windows_amd64 -build-mode:obj -o:speed -source-code-locations:filename -thread-count:2 -out:$obj $*"
}
chkstk=-Wl,-Xlink=-alternatename:__chkstk=___chkstk_ms   # the same thing under Microsoft's name
libs="-lbcrypt -lntdll -luserenv -lsynchronization -lws2_32 -lole32"

case $1 in
prepare)
  [ -f "$cache/root/ucrt64/bin/SDL3.dll" ] || python3 ../packaging/windows/fetch.py "$cache"
  rm -rf "$W"; mkdir -p "$R/vendor/stb" "$W/obj"
  # Odin insists on stb's .lib files, which the Linux download lacks: a view of its folder with empty ones
  for x in base core shared; do ln -s "$O/$x" "$R/$x"; done
  for x in "$O"/vendor/*; do [ "${x##*/}" = stb ] || ln -s "$x" "$R/vendor/"; done
  cp -r "$O/vendor/stb/." "$R/vendor/stb/"
  for x in image truetype image_resize2 image_write rect_pack; do
    "$M-clang" -O2 "-ffile-prefix-map=$O/=" -c "$O/vendor/stb/src/stb_$x.c" -o "$W/stb_$x.o"
    : > "$R/vendor/stb/lib/stb_$x.lib"
  done
  rm -f "$W/libstb.a"; "$M-ar" rcs "$W/libstb.a" "$W"/stb_*.o
  # Microsoft's linker brings the first one. The others are for file times in zip files: "not known", which Odin accepts.
  # The real ones are in icu.dll, which Windows 10 only has since 2019.
  cat > "$W/glue.c" << 'END'
int _fltused = 1;
int ucal_getDefaultTimeZone(void *name, int size, int *status) { *status = 5; return 0; }
int ucal_getWindowsTimeZoneID(void *id, int len, void *name, int size, int *status) { *status = 5; return 0; }
END
  "$M-clang" -c "$W/glue.c" -o "$W/glue.o"
  echo '1 ICON "icon.ico"' > "$W/icon.rc"
  "$M-windres" -I ../packaging/windows "$W/icon.rc" -o "$W/icon.o" ;;
part)
  obj=$W/obj/$(basename "$3" .dll).obj
  object "$2" "$obj"
  "$M-clang" -s -shared $chkstk "$obj" "$W/glue.o" "$W/libstb.a" "$cache/root/ucrt64/bin/SDL3.dll" $libs -o "$3"
  rm "$obj" ;;
start)
  object start "$W/obj/start.obj"
  "$M-clang" -s -municode -mwindows $chkstk "$W/obj/start.obj" "$W/glue.o" "$W/icon.o" $libs -o "$2" ;;
*) sed -n 2,5p "$0"; exit 1 ;;
esac
