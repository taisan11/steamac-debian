#!/usr/bin/env bash
# Boot the Debian guest in a window. Extra arguments go to steamac-vm (see
# `work/out/steamac-vm --help`), e.g. ./run.sh --display 1920x1080 --cpus 6 --mem 8192
set -euo pipefail
out="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/work/out"
exec "$out/steamac-vm" \
    --kernel "$out/Image" \
    --disk "$out/debian.img" \
    "$@"
