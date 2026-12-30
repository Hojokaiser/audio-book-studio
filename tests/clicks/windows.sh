#!/bin/bash
# Installs the .paf.exe with Wine as the PortableApps.com menu does, updates it, and plays click tests in the Windows program:
#   windows.sh <file.paf.exe> <work folder> [names...]        WINE: folder of Wine's programs, else the one in Steam's Proton
# "components" loads the real FFmpeg (95 MB) and only runs if it is named.
# Nothing is shown and nothing outside the work folder is changed. Wine is not Windows: sound, file windows and looks need a real one.
paf=$(readlink -f "$1") work=$(readlink -f "$2"); shift 2
here=$(dirname "$(readlink -f "$0")") id=AudioBookStudioPortable
[ $# -gt 0 ] || set -- add skip pieces old tags encoders unknown play start
export PATH="${WINE:-$HOME/.local/share/Steam/steamapps/common/Proton - Experimental/files/bin}:$PATH"
command -v wine > /dev/null || { echo "Wine not found (set WINE=/folder)"; exit 1; }
export WINEPREFIX=$work/wine WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml,winemenubuilder.exe=" SDL_AUDIODRIVER=dummy SDL_RENDER_DRIVER=software
unset DISPLAY WAYLAND_DISPLAY
C=$WINEPREFIX/drive_c app=$WINEPREFIX/drive_c/PortableApps/$id bad=0
say() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAIL  $2"; bad=1; fi; }
mkdir -p "$WINEPREFIX"
[ -d "$C/PortableApps" ] || { timeout $((90 * ${ABS_PATIENCE:-1})) wine wineboot -u; timeout $((20 * ${ABS_PATIENCE:-1})) wine reg add 'HKCU\Software\Wine\Drivers' /v Graphics /d null /f; mkdir -p "$C/PortableApps"; } > /dev/null 2>&1
rm -rf "$app" "$C/t" "$C/books"; mkdir -p "$C/t"
[ -f "$work/books/old.audiobook" ] || bash "$here/books.sh" "$work/books"
cp -rL "$work/books" "$C/books"; sed -i 's#"path": "[^"]*/shelf/#"path": "C:/books/shelf/#g' "$C/books/old.audiobook"
install() { timeout $((90 * ${ABS_PATIENCE:-1})) wine "$paf" '/DESTINATION=C:\PortableApps\' /SILENT=true > /dev/null 2>&1; }

install && [ -f "$app/$id.exe" ]; say $? install
printf 'load C:\\books\\shelf\nwait\nclick Skip these steps\nclick One file for all\nsleep 100\nclick Convert them\nsleep 300\nproject C:\\t\\by launcher.json\n' > "$C/t/a script.txt"
timeout $((30 * ${ABS_PATIENCE:-1})) wine "$app/$id.exe" --script 'C:\t\a script.txt' > /dev/null 2>&1
for i in $(seq $((40 * ${ABS_PATIENCE:-1}))); do [ -f "$C/t/by launcher.json" ] && break; sleep 0.5; done
[ -f "$C/t/by launcher.json" ] && [ -f "$app/Data/settings.json" ]; say $? "start program, settings in Data"
sleep $((2 * ${ABS_PATIENCE:-1})); cp "$app/Data/settings.json" "$C/t/before.json"; touch "$app/App/old-file"
install && cmp -s "$C/t/before.json" "$app/Data/settings.json" && [ ! -e "$app/App/old-file" ] && [ -f "$app/App/AudioBookStudio/AudioBookStudio.exe" ]; say $? "update keeps Data"
clean() { [ -z "$(cd "$C/users" && find . \( -ipath '*audio*book*studio*' -o -iname '*ffmpeg*' -o -iname 'errors-*' \) -print -quit)" ]; }
clean; say $? "nothing left on the computer"

one() {
    n=$1 d=$C/t/$1; mkdir -p "$d/out"; cd "$d"
    sed "s#@BOOKS@#C:/books#g; s#@OUT@#C:/t/$n/out#g; s#^answer /bin/sh#answer C:/windows/system32/cmd.exe#; s#choose fdkaac…#choose fdkaac.exe…#" "$here/$n.txt" > s.txt
    # Wine has no curl, Windows does. Proton keeps the graphics libraries this FFmpeg asks for in another folder
    # and the program is told that it came with an older FFmpeg, so there is something to load
    [ "$n" = components ] && sed -i 's/"version": "[^"]*"/"version": "8.1.20260101"/' "$app/App/AudioBookStudio/parts/ffmpeg/part.json" &&
        export WINEPATH="Z:$HOME/.cache/audio-book-studio-build/root/ucrt64/bin;Z:$work/graphics" CURL_CA_BUNDLE=Z:/etc/ssl/certs/ca-certificates.crt
    ABS_DATA="C:\\t\\$n\\data" timeout $((100 * ${ABS_PATIENCE:-1})) wine "$app/App/AudioBookStudio/AudioBookStudio.exe" --script s.txt > log 2>&1
    s=$?
    grep -q "SCRIPT OK" log && [ $s = 0 ] && echo "ok    $n" && return
    echo "FAIL  $n"; grep -v wineserver log | sed 's/^/      /' | tail; return 1
}
mkdir -p "$work/graphics"; proton=$(dirname "$(dirname "$(command -v wine)")")
for x in d3d10core d3d11 d3dcompiler_47 dxgi wined3d libvkd3d-1 libvkd3d-shader-1 libvkd3d-utils-1; do
    f=$(find "$proton/lib" -path '*x86_64-windows*' -iname "$x.dll" 2>/dev/null | head -1); [ -n "$f" ] && cp -Lf "$f" "$work/graphics/"
done
export -f one; export C app here work
printf '%s\n' "$@" | xargs -P "${JOBS:-3}" -I{} bash -c 'one {}' || bad=1
clean; say $? "still nothing left on the computer"
exit $bad
