#!/bin/bash
# Runs INSIDE org.freedesktop.Platform: gathers FFmpeg (as a part), curl, SDL3 and every library they need.   collect.sh <AppDir>
set -euo pipefail
out=$1 L=/usr/lib/x86_64-linux-gnu
ff=$out/bin/parts/ffmpeg
mkdir -p "$out"/{bin,tools,lib,fallback,share/licenses} "$ff"/{bin,exe,lib}
libs() { ldd "$@" 2>/dev/null | awk '/=> \//{print $3}' | sort -u; }
cp -L /usr/bin/curl "$out/bin/"
printf '#!/bin/sh\nexec "$APPDIR/lib/ld-linux-x86-64.so.2" --inhibit-cache --library-path "$APPDIR/lib:$APPDIR/fallback" "$APPDIR/bin/curl" "$@"\n' > "$out/tools/curl"
chmod 755 "$out/tools/curl"
# FFmpeg is a part of its own, so it has everything it needs in its folder, glibc included
for t in ffmpeg ffprobe; do
    cp -L /usr/bin/$t "$ff/exe/"
    printf '#!/bin/sh\nhere=$(dirname "$(dirname "$(readlink -f "$0")")")\nexec "$here/lib/ld-linux-x86-64.so.2" --inhibit-cache --library-path "$here/lib" "$here/exe/%s" "$@"\n' $t > "$ff/bin/$t"
    chmod 755 "$ff/bin/$t"
done
for l in $(libs /usr/bin/ffmpeg /usr/bin/ffprobe); do cp -Ln "$l" "$ff/lib/"; done
cp -L /lib64/ld-linux-x86-64.so.2 "$ff/lib/"
# lib/: found before the computer's own. Only glibc, the compiler's libraries and SDL3 itself.
for l in libc.so.6 libm.so.6 libdl.so.2 libpthread.so.0 librt.so.1 libresolv.so.2 libutil.so.1 libgcc_s.so.1 libstdc++.so.6 libSDL3.so.0 \
    libnss_files.so.2 libnss_dns.so.2 libanl.so.1 libmvec.so.1; do
    if [ -e $L/$l ]; then cp -L $L/$l "$out/lib/"; fi
done
cp -L /lib64/ld-linux-x86-64.so.2 "$out/lib/"
# fallback/: everything else; the last ones are opened by name, so ldd does not show them
extra=$(for l in libX11.so.6 libXext.so.6 libXcursor.so.1 libXi.so.6 libXrandr.so.2 libXfixes.so.3 libXss.so.1 libpulse.so.0 libpipewire-0.3.so.0 libasound.so.2 libdbus-1.so.3; do
    ls $L/$l 2>/dev/null || true; done)
for l in $(libs /usr/bin/curl $L/libSDL3.so.0 $extra) $extra; do
    if [ ! -e "$out/lib/${l##*/}" ]; then cp -Ln "$l" "$out/fallback/"; fi
done
cp -L /etc/ssl/certs/ca-certificates.crt "$out/share/"
cp -rL /usr/share/licenses/. "$out/share/licenses/" 2>/dev/null || true
