#!/usr/bin/env bash
# Скачивает USDZ-модели из Apple AR Quick Look Gallery в ios/Models.
# Запускается в CI перед сборкой iOS (или вручную на Mac).
# Мебель скачивает отдельно scripts/fetch_furniture.py (Poly Haven).
set -uo pipefail

BASE="https://developer.apple.com/quick-look-gallery/models"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/ios/Models"
mkdir -p "$OUT"

FILES=(
  "teapot/teapot.usdz"
  "stratocaster/fender_stratocaster.usdz"
  "vintagerobot2k/robot.usdz"
  "toycar/toy_car.usdz"
)

ok=0
for f in "${FILES[@]}"; do
  name="$(basename "$f")"
  if [ -s "$OUT/$name" ] || curl -fsSL --retry 3 -o "$OUT/$name" "$BASE/$f"; then
    echo "ok   $name ($(du -h "$OUT/$name" | cut -f1))"
    ok=$((ok + 1))
  else
    echo "FAIL $name"
    rm -f "$OUT/$name"
  fi
done

echo "Downloaded $ok of ${#FILES[@]} USDZ models"
[ "$ok" -ge 2 ] || { echo "Too few models downloaded"; exit 1; }
