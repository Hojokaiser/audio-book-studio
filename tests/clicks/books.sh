#!/bin/bash
# Makes the sample books the click scripts use:  books.sh <folder>
set -e
mkdir -p "$1"; T=$(readlink -f "$1"); cd "$T"
g() { ffmpeg -v error -y -f lavfi -i "sine=$1:d=$2" "${@:3}"; }
mkdir -p "shelf/The Lost Lighthouse" "shelf/Home Waters" "shelf/Treasure Island" "fit/Home Waters" "pz/The Lost Lighthouse" "lng/Qzx Vorlesung Neun" "print/The Hobbit"
i=0
for n in "01 Opening" "02 The Storm part 1" "03 The Storm part 2" "04 Morning"; do i=$((i+1)); g $((200*i)) $((40+i*5)) -b:a 64k "shelf/The Lost Lighthouse/$n.mp3" & done
for i in 1 2 3; do g $((300*i)) $((30+i*5)) -c:a aac -b:a 64k "shelf/Home Waters/0$i Part.m4a" & done
g 250 40 -b:a 64k "shelf/Treasure Island/01 The Old Sea-Dog.mp3" &
g 350 45 -ac 2 -b:a 128k "shelf/Treasure Island/02 Black Dog.mp3" &
g 450 50 -b:a 64k "shelf/Treasure Island/03 The Black Spot.mp3" &
i=0
for n in "01 Opening" "02 The Storm part 1" "03 The Storm part 2" "04 The Storm part 3" "05 Morning"; do i=$((i+1)); g $((200*i)) $((40+i*7)) -b:a 64k "pz/The Lost Lighthouse/$n.mp3" & done
ffmpeg -v error -y -f lavfi -i anullsrc=r=8000:cl=mono -t 18620 -b:a 8k "fit/Home Waters/Home Waters.mp3" &
ffmpeg -v error -y -f lavfi -i "sine=f=300:d=60:r=22050" -af "volume=0:enable='between(t,20,23)+between(t,41,44)'" "lng/Qzx Vorlesung Neun/long.mp3" &
ffmpeg -v error -y -f lavfi -i "color=orange:s=900x1200" -frames:v 1 cover.png &
for i in 1 2 3; do g $((250*i)) $((30+i)) -b:a 64k "print/The Hobbit/0$i.mp3" & done
wait

# a project as the first version saved it: books without tags of their own, no settings for one file per book
python3 - "$T" <<'P'
import json, sys
t = sys.argv[1]
f = lambda i, n, b: {"id": f"f{i}", "path": f"{t}/shelf/{n}", "duration": 40000, "codec": "mp3", "rate": 44100, "channels": 1, "bitrate": 64000,
                     "tags": {}, "marks": [], "cover": None, "book": b, "parts": [{"id": f"p{i}", "start": 0, "chapter": f"c{i}"}]}
json.dump({"v": 1, "tags": {"title": "Old one", "author": "Ann"}, "more": [], "cover": None,
           "books": [{"id": "b1", "name": "First"}, {"id": "b2", "name": "Second"}],
           "files": [f(1, "The Lost Lighthouse/01 Opening.mp3", "b1"), f(2, "Treasure Island/01 The Old Sea-Dog.mp3", "b2")],
           "chapters": [{"id": "c1", "name": "One"}, {"id": "c2", "name": "Two"}],
           "out": {"format": "auto", "copy": True, "bitrate": 0, "mono": False, "names": "prefix"}}, open(t + "/old.audiobook", "w"))
P
