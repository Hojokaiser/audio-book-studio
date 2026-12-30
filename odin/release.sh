#!/bin/sh
# Sends a fix out as an update of only the parts that changed.
#   ./release.sh setup https://address     once: your signing key, and the web folder the files will be in
#   ./release.sh ["What is new"]           builds what changed for Linux and Windows and writes ../dist/updates/
#   ./release.sh upload                    puts them on GitHub, the list last. Users see it under "Components and updates".
set -e
cd "$(dirname "$0")"
if [ "$1" = upload ]; then
    repo=Hojokaiser/audio-book-studio
    there=$(gh release view parts -R $repo --json assets --jq '.assets[].name')
    for f in ../dist/updates/*.abspart; do echo "$there" | grep -qxF "$(basename "$f")" || gh release upload parts "$f" -R $repo; done
    exec gh release upload parts ../dist/updates/index.json --clobber -R $repo
fi
[ "$1" != setup ] || exec python3 tools/release.py setup "$2"
../credit/seal.py check
python3 tools/split.py linux --record
python3 tools/split.py windows --record
NOTES=$1 python3 tools/release.py pack linux windows
