#!/bin/sh
# Builds the native addon (output lands in
# native/hello.<os>-<arch>.addon).
set -e
HERE="$(dirname "$0")"
carne build "$HERE/hello.nim"
