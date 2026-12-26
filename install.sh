#!/bin/sh
# Adds Audio Book Studio to your app grid (this user only). Undo: delete the file below.
here=$(cd "$(dirname "$0")" && pwd)
out="${XDG_DATA_HOME:-$HOME/.local/share}/applications/io.github.hojokaiser.AudioBookStudio.desktop"
mkdir -p "$(dirname "$out")"
cat > "$out" <<END
[Desktop Entry]
Type=Application
Name=Audio Book Studio
Comment=Join audio files into one book with chapters
Exec="$here/audio-book-studio" %F
Icon=audio-x-generic
Categories=AudioVideo;Audio;GTK;
MimeType=audio/mpeg;audio/mp4;audio/x-m4b;audio/flac;audio/ogg;
StartupWMClass=io.github.hojokaiser.AudioBookStudio
END
echo "Added $out"
