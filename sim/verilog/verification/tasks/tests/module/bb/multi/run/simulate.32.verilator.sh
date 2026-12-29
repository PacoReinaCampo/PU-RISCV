#!/usr/bin/env bash
set -eu
cd -- "$(dirname -- "$0")/../bin"
exec make XLEN=32 SIM=verilator "$@"
