#!/usr/bin/env bash
# Run each synthesizer's own cleanup, starting with the deepest directories.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
case "${1-}" in
  '') preview=false ;;
  --dry-run) preview=true ;;
  *) printf 'Uso: %s [--dry-run]\n' "$0" >&2; exit 2 ;;
esac
if (( $# > 1 )); then
  printf 'Uso: %s [--dry-run]\n' "$0" >&2
  exit 2
fi

# Do not follow symlinks or invoke this driver. NUL separates arbitrary paths.
find . -depth -type f -name clean.sh ! -samefile ./clean.sh -print0 |
(
  total=0
  failed=0
  while IFS= read -r -d '' script; do
    total=$((total + 1))
    if "$preview"; then
      printf '%q\n' "$script"
    elif ! (cd -- "${script%/*}" && exec bash ./clean.sh) </dev/null; then
      printf 'Falló la limpieza en %q\n' "$script" >&2
      failed=$((failed + 1))
    fi
  done
  if "$preview"; then
    printf 'Scripts encontrados: %d\n' "$total" >&2
  else
    printf 'Scripts ejecutados: %d. Fallidos: %d.\n' "$total" "$failed"
  fi
  exit "$((failed != 0))"
)
