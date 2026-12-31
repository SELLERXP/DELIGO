#!/usr/bin/env bash
# Build one existing Deligo Flutter web app at its own HTTPS origin.
# No Workers/Functions, paid services, Firebase files, or privileged database keys.
set -euo pipefail
case "${1:-}" in
  rider|driver|partner|admin) role="$1" ;;
  *) echo "Usage: bash deployment/cloudflare-build.sh rider|driver|partner|admin" >&2; exit 2 ;;
esac
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
app="$repo/deligo_$role"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
# Copy only the explicitly allowed client values; never log their contents.
python3 - "$tmp/public.json" "$role" <<'PY'
import json, os, pathlib, sys, urllib.parse
try:
    d = json.loads(os.environ["DELIGO_PUBLIC_CONFIG_JSON"])
    url = d["SUPABASE_URL"]
    key = d["SUPABASE_PUBLISHABLE_KEY"]
    u = urllib.parse.urlparse(url)
    assert u.scheme == "https" and u.hostname and not u.username and not u.password
    assert isinstance(key, str) and key.startswith("sb_publishable_")
    out = {"SUPABASE_URL": url, "SUPABASE_PUBLISHABLE_KEY": key}
    if sys.argv[2] in ("rider", "driver"):
        maps = d["GEOAPIFY_API_KEY"]
        assert isinstance(maps, str) and maps.strip()
        out["GEOAPIFY_API_KEY"] = maps.strip()
    pathlib.Path(sys.argv[1]).write_text(json.dumps(out), encoding="utf-8")
except (KeyError, ValueError, AssertionError, TypeError):
    sys.exit("Missing or invalid DELIGO_PUBLIC_CONFIG_JSON; use client-only configuration (publishable key, not service-role key).")
PY
chmod 600 "$tmp/public.json"
# Use the exact Flutter version from the existing Deligo projects.
version=3.50.3
revision=493b58a7f990b9f69491a0116208c713946ece77
git clone --depth 1 --branch "$version" https://github.com/flutter/flutter.git "$tmp/flutter"
test "$(git -C "$tmp/flutter" rev-parse HEAD)" = "$revision"
export PATH="$tmp/flutter/bin:$PATH"
export CI=true
flutter --disable-analytics
flutter --version
flutter precache --web
cd "$app"
flutter pub get
flutter analyze --no-fatal-infos
flutter test --reporter expanded
flutter build web --release --no-web-resources-cdn --no-pub --dart-define-from-file="$tmp/public.json"
test -s build/web/index.html
test -s build/web/flutter_bootstrap.js
cat > build/web/_headers <<'HEADERS'
/*
  X-Content-Type-Options: nosniff
  X-Robots-Tag: noindex, nofollow
  X-Frame-Options: DENY
  Referrer-Policy: strict-origin-when-cross-origin
/index.html
  Cache-Control: no-cache
/flutter_bootstrap.js
  Cache-Control: no-cache
/main.dart.js
  Cache-Control: no-cache
HEADERS
# Cloudflare Pages caps a single static file at 25 MiB.
python3 - <<'PY'
from pathlib import Path
large = [str(p.relative_to("build/web")) for p in Path("build/web").rglob("*") if p.is_file() and p.stat().st_size > 25 * 1024 * 1024]
if large:
    raise SystemExit("Static assets exceed Pages single-file limit: " + ", ".join(large))
PY
echo "Deligo $role: test web build ready"
