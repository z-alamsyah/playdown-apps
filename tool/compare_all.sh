#!/usr/bin/env bash
# Compare every golden test/goldens/<id>.png with design/reference/NN-<id>.png
# and print a table. Side-by-side images go to build/compare/<id>-side.png.
#
#   tool/compare_all.sh            # all ids that have a golden
#   tool/compare_all.sh P1 P4 T3   # only these ids
#   TOL=24 tool/compare_all.sh     # looser tolerance (default 16)
#
# Columns: full / screen (inside bezel) / app (screen minus status and
# gesture bars) similarity in %, and the three largest differing regions.
set -euo pipefail
cd "$(dirname "$0")/.."
TOL="${TOL:-16}"
OUT="${OUT:-build/compare}"

ids=("$@")
if [ ${#ids[@]} -eq 0 ]; then
  for ref in design/reference/*.png; do
    base="$(basename "$ref" .png)"
    ids+=("${base#*-}")
  done
fi

printf '%-6s %-12s %8s %8s %8s  %s\n' id reference full screen app 'largest regions (x,y,wxh)'
printf '%-6s %-12s %8s %8s %8s  %s\n' ------ ------------ -------- -------- -------- --------------------------
for id in "${ids[@]}"; do
  ref="$(ls design/reference/*-"$id".png 2>/dev/null | head -1 || true)"
  gold="test/goldens/$id.png"
  if [ -z "$ref" ]; then
    printf '%-6s %-12s %s\n' "$id" '?' 'no reference image'
    continue
  fi
  if [ ! -f "$gold" ]; then
    printf '%-6s %-12s %8s %8s %8s  %s\n' "$id" "$(basename "$ref")" - - - 'no golden yet'
    continue
  fi
  line="$(python3 tool/compare.py "$gold" "$ref" --tol "$TOL" --out "$OUT" --summary)"
  IFS=$'\t' read -r name full screen app regions <<<"$line"
  printf '%-6s %-12s %8s %8s %8s  %s\n' "$id" "$(basename "$ref")" "$full" "$screen" "$app" "$regions"
done
