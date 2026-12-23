#!/usr/bin/env bash
# Stage Firebase Hosting dist via firebase/scripts/stage-hosting.sh, then verify marketing HTML asset refs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ADMIN="$ROOT/firebase/admin"
DIST="$ADMIN/dist"
PROMO="$ROOT/web/assets/promo"

echo "verify-staged-marketing-assets: installing admin deps and running stage-hosting.sh"
if [ ! -d "$ADMIN/node_modules" ]; then
  npm ci --prefix "$ADMIN"
fi
bash "$ROOT/firebase/scripts/stage-hosting.sh"

# --- Staging coverage for pages that should ship (do not edit firebase/** here) ---
declare -A EXPECTED_DIST
EXPECTED_DIST[index.html]=1
EXPECTED_DIST[join.html]=1
EXPECTED_DIST[league.html]=1
EXPECTED_DIST[support.html]=1
EXPECTED_DIST[privacy/index.html]=1
EXPECTED_DIST[terms/index.html]=1
EXPECTED_DIST[assets/promo/site-theme.css]=1
EXPECTED_DIST[assets/promo/site-theme.js]=1

staging_gaps=0
for rel in "${!EXPECTED_DIST[@]}"; do
  if [ ! -e "$DIST/$rel" ]; then
    echo "::error::stage-hosting.sh did not produce dist/$rel (John: add copy step in firebase/scripts/stage-hosting.sh)" >&2
    staging_gaps=$((staging_gaps + 1))
  fi
done
if [ "$staging_gaps" -ne 0 ]; then
  echo "::error::$staging_gaps expected dist path(s) missing after stage-hosting.sh — see errors above" >&2
  exit 1
fi

# --- Byte-identical images under web/assets (placeholder guard) ---
ASSETS="$ROOT/web/assets"
python3 - "$ASSETS" "$PROMO" <<'PY'
import hashlib, sys
from pathlib import Path

assets = Path(sys.argv[1])
promo = Path(sys.argv[2])
suffixes = {".png", ".jpg", ".jpeg", ".webp", ".gif"}
images: list[Path] = []
for p in sorted(assets.iterdir()) if assets.is_dir() else []:
    if p.is_file() and p.suffix.lower() in {".png", ".jpg", ".jpeg"}:
        images.append(p)
if promo.is_dir():
    for p in sorted(promo.iterdir()):
        if p.is_file() and p.suffix.lower() in suffixes:
            images.append(p)
by_hash: dict[str, list[str]] = {}
for p in images:
    label = p.relative_to(assets).as_posix()
    h = hashlib.sha256(p.read_bytes()).hexdigest()
    by_hash.setdefault(h, []).append(label)
dups = [names for names in by_hash.values() if len(names) > 1]
if dups:
    for names in dups:
        print(f"::error::Duplicate image bytes: {', '.join(names)}", file=sys.stderr)
    sys.exit(1)
print(f"marketing image uniqueness: OK ({len(images)} files)")
PY

# --- Resolve asset refs in shipped HTML as deployed on Hosting ---
WEB_PAGES=(
  "$ROOT/web/index.html:/index.html"
  "$ROOT/web/join.html:/join.html"
  "$ROOT/web/league.html:/league.html"
  "$ROOT/web/support.html:/support.html"
  "$ROOT/web/privacy/index.html:/privacy/index.html"
  "$ROOT/web/terms/index.html:/terms/index.html"
)

missing=0
while IFS= read -r line; do
  [ -z "$line" ] && continue
  ref="${line%%	*}"
  base="${line#*	}"
  if [ ! -e "$base" ]; then
    echo "::error::Missing staged asset: $ref (expected $base)" >&2
    missing=$((missing + 1))
  fi
done < <(
  python3 - "$DIST" "${WEB_PAGES[@]}" <<'PY'
import re, sys
from pathlib import Path
from urllib.parse import urljoin

dist = Path(sys.argv[1])
pages = sys.argv[2:]
asset_re = re.compile(r"\.(css|js|png|jpe?g|webp|svg|gif|mp4|webm|woff2?|txt|xml)(\?|#|$)", re.I)

def skip_url(u: str) -> bool:
    return u.startswith(("http://", "https://", "//", "mailto:", "tel:", "#", "pickems:"))

def refs_from_html(text: str):
    out = []
    for m in re.finditer(r"<img\b[^>]*>", text, re.I):
        tag = m.group(0)
        for attr in ("src",):
            sm = re.search(rf'\b{attr}="([^"]+)"', tag, re.I)
            if sm:
                out.append(sm.group(1))
    for m in re.finditer(r"<source\b[^>]*>", text, re.I):
        tag = m.group(0)
        for attr in ("src", "srcset"):
            sm = re.search(rf'\b{attr}="([^"]+)"', tag, re.I)
            if not sm:
                continue
            val = sm.group(1)
            if attr == "srcset":
                for part in val.split(","):
                    tok = part.strip().split()
                    if tok:
                        out.append(tok[0])
            else:
                out.append(val)
    for attr in ("src", "href"):
        for m in re.finditer(rf'\b{attr}="([^"]+)"', text):
            u = m.group(1)
            if skip_url(u):
                continue
            if attr == "href" and u.startswith("/") and not asset_re.search(u):
                continue
            if attr == "href" and not asset_re.search(u) and not u.startswith(("../", "/")):
                continue
            out.append(u)
    for m in re.finditer(r'srcset="([^"]+)"', text):
        for part in m.group(1).split(","):
            tok = part.strip().split()
            if tok and not skip_url(tok[0]):
                out.append(tok[0])
    return out

seen = set()
for entry in pages:
    src_s, url_path = entry.split(":", 1)
    text = Path(src_s).read_text(encoding="utf-8")
    base_url = "https://pickems-fb.web.app" + url_path.rsplit("/", 1)[0] + "/"
    if url_path.count("/") <= 1:
        base_url = "https://pickems-fb.web.app/"
    for ref in refs_from_html(text):
        if skip_url(ref):
            continue
        abs_url = urljoin(base_url, ref)
        path = abs_url.split("?", 1)[0].split("#", 1)[0]
        if not path.startswith("https://pickems-fb.web.app/"):
            continue
        rel = path[len("https://pickems-fb.web.app/") :]
        key = (rel, ref)
        if key in seen:
            continue
        seen.add(key)
        target = dist / rel
        print(f"{ref}\t{target}")
PY
)

if [ "$missing" -ne 0 ]; then
  echo "::error::$missing missing asset(s) under $DIST" >&2
  exit 1
fi

echo "verify-staged-marketing-assets: stage-hosting dist OK; ${#WEB_PAGES[@]} HTML pages; all asset refs resolve under $DIST"