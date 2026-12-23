#!/usr/bin/env bash
# Apply macOS CI marketing-web PNG exports to web/assets (see PickemsTests/MarketingWebSnapshotTests.swift).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${1:-$ROOT/build/marketing-web}"
PROMO="$ROOT/web/assets/promo"
WEB_ASSETS="$ROOT/web/assets"

if [ ! -d "$SRC" ]; then
  echo "::error::Missing snapshot directory: $SRC" >&2
  exit 1
fi

require() {
  local f="$1"
  if [ ! -f "$f" ]; then
    echo "::error::Expected export $f" >&2
    exit 1
  fi
}

phone_jpg() {
  local in="$1" out="$2"
  magick "$in" -strip -quality 88 "$out"
}

marketing_card() {
  local in="$1" out="$2"
  local w h crop_h
  read -r w h < <(magick identify -format '%w %h' "$in")
  crop_h=$(( w * 3 / 4 ))
  if [ "$crop_h" -gt "$h" ]; then crop_h=$h; fi
  magick "$in" -gravity North -crop "${w}x${crop_h}+0+0" +repage -resize 1200x900! -strip "$out"
}

webp_for_png() {
  local png="$1"
  cwebp -quiet -q 82 "$png" -o "${png%.png}.webp"
}

for scheme in light dark; do
  require "$SRC/bowl-bonanza-pick-list-${scheme}.png"
  require "$SRC/pickems-comfortable-${scheme}.png"
  require "$SRC/pickems-dense-playoffs-${scheme}.png"
  require "$SRC/pick-reminders-promo-${scheme}.png"
done

for scheme in light dark; do
  phone_jpg "$SRC/bowl-bonanza-pick-list-${scheme}.png" "$PROMO/bowl-bonanza-pick-list-${scheme}.jpg"
done

marketing_card "$SRC/pickems-comfortable-light.png" "$PROMO/card-02-pickems.png"
marketing_card "$SRC/pickems-dense-playoffs-light.png" "$PROMO/card-03-dense-grid.png"
marketing_card "$SRC/pick-reminders-promo-light.png" "$PROMO/card-16-pick-reminders.png"

# Use comfortable light export for the classic phone shot in the game-day loop section.
phone_jpg "$SRC/pickems-comfortable-light.png" "$WEB_ASSETS/spread-pickems.jpg"

webp_for_png "$PROMO/card-02-pickems.png"
webp_for_png "$PROMO/card-03-dense-grid.png"
webp_for_png "$PROMO/card-16-pick-reminders.png"

echo "Applied marketing-web snapshots from $SRC"