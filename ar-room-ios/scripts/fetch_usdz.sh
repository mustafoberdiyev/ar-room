#!/usr/bin/env bash
# Скачивает USDZ-модели из Apple AR Quick Look Gallery в ios/Models.
# Запускается в CI перед сборкой iOS (или вручную на Mac).
# Ещё 6 предметов мебели (стол, стул, диван, стеллаж, торшер, тумба) строятся в коде,
# поэтому в каталоге всегда не меньше 10 моделей, даже если пара ссылок перестанет работать.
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
  "drummertoy/toy_drummer.usdz"
  "biplane/toy_biplane_realistic.usdz"
  "basketball/ball_basketball_realistic.usdz"
  "kids-slide/slide.usdz"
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
# 6 процедурных + минимум 4 USDZ = 10 моделей
[ "$ok" -ge 4 ] || { echo "Too few models downloaded"; exit 1; }
