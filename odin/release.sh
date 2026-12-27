#!/bin/sh
# Sends a fix out as an update of only the parts that changed.
#   ./release.sh setup https://address     once: your signing key, and the web folder the files will be in
#   ./release.sh ["What is new"]           builds what changed for Linux and Windows and writes ../dist/updates/
# Then upload that folder. Users see it under "Components and updates".
set -e
cd "$(dirname "$0")"
[ "$1" != setup ] || exec python3 tools/release.py setup "$2"
../credit/seal.py check
python3 tools/split.py linux --record
python3 tools/split.py windows --record
NOTES=$1 python3 tools/release.py pack linux windows
