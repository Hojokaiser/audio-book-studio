#!/bin/bash
# Plays the user in the real window, off the screen:  run.sh <program> <work folder> [names...]
# <program> is odin/bin/audio-book-studio or the AppRun of an unpacked AppImage. @BOOKS@ and @OUT@ in the scripts are filled in.
# Six at a time, or JOBS=3. On a busy computer ABS_PATIENCE=3 waits three times as long. Pictures and projects land in <work folder>/<name>/.
exe=$(readlink -f "$1") work=$(readlink -f "$2"); shift 2
here=$(dirname "$(readlink -f "$0")") root=$(dirname "$(dirname "$(dirname "$(readlink -f "$0")")")")
[ $# -gt 0 ] || set -- $(cd "$here" && ls *.txt | sed 's/\.txt$//' | grep -vx components)
[ -f "$work/books/old.audiobook" ] || # made last, so the set is complete
    bash "$here/books.sh" "$work/books"
one() {
    n=$1 d=$work/$1; rm -rf "$d"; mkdir -p "$d/data" "$d/out"
    sed "s#@BOOKS@#$work/books#g; s#@OUT@#$d/out#g" "$here/$n.txt" > "$d/$n.txt"; cd "$d"
    export SDL_AUDIODRIVER=dummy SDL_VIDEO_DRIVER=offscreen SDL_RENDER_DRIVER=software
    net=; [ $n = offline ] && net=http://127.0.0.1:9
    case $exe in
    *AppRun) HTTPS_PROXY=$net XDG_DATA_HOME=$d/data timeout $((100 * ${ABS_PATIENCE:-1})) "$exe" --script "$n.txt" ;;
    *) flatpak run --user --no-documents-portal --filesystem="$root" --filesystem="$work" --share=network --env=HTTPS_PROXY=$net --env=XDG_DATA_HOME="$d/data" \
        --env=ABS_PATIENCE=${ABS_PATIENCE:-1} --env=SDL_AUDIODRIVER=dummy --env=SDL_VIDEO_DRIVER=offscreen --env=SDL_RENDER_DRIVER=software --cwd="$d" \
        --command=timeout org.freedesktop.Platform//26.08 $((100 * ${ABS_PATIENCE:-1})) "$exe" --script "$n.txt" ;;
    esac > log 2>&1
    s=$?
    for f in *.bmp; do [ -f "$f" ] && ffmpeg -v error -y -i "$f" "${f%.bmp}.png" && rm "$f"; done
    [ $s = 0 ] && echo "ok    $n" || { echo "FAIL  $n"; sed "s/^/      /" log | tail -12; }
    return $s
}
export -f one; export exe work here root
printf '%s\n' "$@" | xargs -P ${JOBS:-6} -I{} bash -c 'one {}'
