#!/bin/sh
# Builds Audio Book Studio. No key is needed: the sealed credit comes with the source.
#   ./build.sh                                  the program for Linux, in odin/bin/
#   ./build.sh packages [windows flatpak appimage]   everything people download, in dist/
set -e
cd "$(dirname "$0")"
credit/seal.py check
case ${1:-} in
"") exec odin/build.sh ;;
packages) shift; exec odin/package.sh "$@" ;;
*) sed -n 2,4p "$0"; exit 1 ;;
esac
