#!/bin/sh
# Builds the browser demo (lib/main_demo.dart) into <target>, e.g. site/demo of the docs website.
# Usage: app/tool/build_demo.sh <target> [base-href]
set -eu
mkdir -p "$1"
target=$(cd "$1" && pwd)
base=${2:-/familienhub/demo/}
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)
flutter pub get
# --no-web-resources-cdn: CanvasKit from the same site instead of gstatic.com
flutter build web --release --target lib/main_demo.dart --base-href "$base" --no-web-resources-cdn \
  --dart-define=FH_VERSION="$version-demo"
tool/local_fonts.sh build/web
# The demo is a page, not an installed app: no push worker, no web app manifest
rm build/web/push-sw.js build/web/manifest.json
find build/web/canvaskit -name '*.symbols' -delete # debug data, 10 MB
sed -i -e '/navigator\.serviceWorker\.register/d' -e '/rel="manifest"/d' -e 's#<title>[^<]*</title>#<title>Familienhub Demo</title>#' \
  build/web/index.html
if grep -qE 'push-sw|manifest\.json' build/web/index.html || ! grep -q '<title>Familienhub Demo</title>' build/web/index.html; then
  echo "build_demo.sh: web/index.html has changed, adjust the sed lines" >&2
  exit 1
fi
cp -R build/web/. "$target/"
echo "demo written to $target"
