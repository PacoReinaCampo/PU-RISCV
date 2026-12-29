#!/usr/bin/env bash
set -eu
cd -- "$(dirname -- "$0")"
exec make simulate "$@"
