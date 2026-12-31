#!/bin/sh
# Downloads the fonts Flutter would otherwise load from fonts.gstatic.com while the web app runs: emojis and every
# script Roboto does not cover. web/flutter_bootstrap.js points Flutter to them.
# Usage: app/tool/local_fonts.sh <web build>   (after `flutter build web`)
set -eu
tool=$(cd "$(dirname "$0")" && pwd)
cd "$1"
target=assets/fonts/fallback
# The engine's own list, compiled into the app: <font>/v<version>/<file>
fonts=$(LC_ALL=C grep -ohE '[a-z0-9]+/v[0-9]+/[A-Za-z0-9._-]+\.(woff2|ttf)' main.dart.js | sort -u)
count=$(echo "$fonts" | wc -l)
if [ "$count" -lt 100 ]; then
  echo "local_fonts.sh: only $count fonts found in main.dart.js, has Flutter changed the list?" >&2
  exit 1
fi
echo "$fonts" | sed "s#.*#url = \"https://fonts.gstatic.com/s/&\"\noutput = \"$target/&\"#" \
  | curl --fail --silent --show-error --retry 3 --parallel --create-dirs --config -
found=$(find "$target" -mindepth 2 -type f -size +0 | wc -l)
[ "$found" -eq "$count" ] || { echo "local_fonts.sh: $found of $count fonts downloaded" >&2; exit 1; }
cp "$tool/noto-fonts-license.txt" "$target/LICENSE.txt"
# curl creates directories that only their owner can open, and the hub does not run as root
chmod -R a+rX "$target"
echo "local fonts: $count files"
