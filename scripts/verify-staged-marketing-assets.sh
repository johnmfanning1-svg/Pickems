#!/usr/bin/env bash
# Mirror firebase/scripts/stage-hosting.sh static copies (origin/main) and verify asset refs resolve.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$(mktemp -d)"
trap 'rm -rf "$DIST"' EXIT

mkdir -p "$DIST"/{.well-known,assets/promo}
cp "$ROOT/web/index.html" "$DIST/index.html"
cp "$ROOT/web/join.html" "$DIST/join.html"
cp "$ROOT/web/league.html" "$DIST/league.html"
cp "$ROOT/web/support.html" "$DIST/support.html"
cp "$ROOT/web/robots.txt" "$DIST/robots.txt"
cp "$ROOT/web/sitemap.xml" "$DIST/sitemap.xml"
cp "$ROOT/web/.well-known/apple-app-site-association" "$DIST/.well-known/apple-app-site-association"
cp "$ROOT/web/apple-app-site-association" "$DIST/apple-app-site-association"
cp "$ROOT/web/assets/logo.png" "$DIST/assets/logo.png"
cp "$ROOT/web/assets/promo.mp4" "$DIST/assets/promo.mp4"
cp "$ROOT/web/assets/promo-poster.jpg" "$DIST/assets/promo-poster.jpg"
cp "$ROOT/web/assets/home.jpg" "$DIST/assets/home.jpg"
cp "$ROOT/web/assets/select-games.jpg" "$DIST/assets/select-games.jpg"
cp "$ROOT/web/assets/spread-pickems.jpg" "$DIST/assets/spread-pickems.jpg"
cp "$ROOT/web/assets/leagues.jpg" "$DIST/assets/leagues.jpg"
cp "$ROOT/web/assets/signin.jpg" "$DIST/assets/signin.jpg"
cp -a "$ROOT/web/assets/promo/." "$DIST/assets/promo/"

STAGED=(
  "$DIST/index.html"
  "$DIST/join.html"
  "$DIST/league.html"
  "$DIST/support.html"
)

missing=0
check_path() {
  local ref="$1"
  local base
  if [[ "$ref" == /* ]]; then
    base="$DIST$ref"
  else
    base="$DIST/$ref"
  fi
  if [ ! -e "$base" ]; then
    echo "::error::Missing staged asset: $ref (expected $base)" >&2
    missing=$((missing + 1))
  fi
}

for html in "${STAGED[@]}"; do
  while IFS= read -r ref; do
    [ -z "$ref" ] && continue
  check_path "$ref"
  done < <(python3 - "$html" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
refs = []
for attr in ("src", "href"):
    for m in re.finditer(rf'{attr}="([^"]+)"', text):
        u = m.group(1)
        if u.startswith(("http://", "https://", "//", "mailto:", "tel:", "#", "pickems:")):
            continue
        if attr == "href" and u.startswith("/") and not re.search(r"\.(css|js|png|jpe?g|webp|svg|mp4|xml|txt)(\?|$)", u, re.I):
            continue
        refs.append(u)
for m in re.finditer(r'srcset="([^"]+)"', text):
    for part in m.group(1).split(","):
        tok = part.strip().split()[0]
        if tok.startswith("http"):
            continue
        refs.append(tok)
for r in refs:
    print(r)
PY
)
done

if [ "$missing" -ne 0 ]; then
  echo "::error::$missing missing asset(s) under $DIST" >&2
  exit 1
fi

echo "verify-staged-marketing-assets: all references resolve in staged dist ($DIST)"