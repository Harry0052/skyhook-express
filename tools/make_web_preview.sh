#!/bin/sh
# Builds the browser preview of a game: the Godot web export in play/, inside
# a page that shows it in a phone frame (full screen on a real phone).
#   tools/make_web_preview.sh <output dir>      (run from the project folder; needs GODOT and the export templates)
# The output is what the gh-pages branch holds (served by GitHub Pages).
set -eu
GODOT="${GODOT:-godot}"
OUT="${1:?output directory}"
cd "$(dirname "$0")/.."
mkdir -p "$OUT/play"
"$GODOT" --headless --path . --export-release "Web" "$OUT/play/index.html" >/dev/null 2>&1 || true
[ -f "$OUT/play/index.wasm" ] || { echo "web export failed" >&2; exit 1; }
cfg() { sed -n "s#^$1=\"\{0,1\}\([^\"]*\)\"\{0,1\}\$#\1#p" project.godot | head -1; }
TITLE="$(cfg config/name)"
DESC="$(cfg config/description)"
W="$(cfg window/size/viewport_width)"
H="$(cfg window/size/viewport_height)"
ORIENT=portrait; [ "$W" -gt "$H" ] && ORIENT=land
# the boot colour, as hex
BG="$(sed -n 's/^boot_splash\/bg_color=Color(\(.*\))$/\1/p' project.godot | awk -F', *' '{printf "%02X%02X%02X", $1*255+0.5, $2*255+0.5, $3*255+0.5}')"
[ -n "$BG" ] || BG=2A4670
# dark text on a light background, light text on a dark one
hx() { printf '%d' "0x$(printf '%s' "$BG" | cut -c"$1")"; }
INK=F4F6FF; [ $((299 * $(hx 1-2) + 587 * $(hx 3-4) + 114 * $(hx 5-6))) -gt 150000 ] && INK=1B2233
# HTML-escape, then protect & and | for the sed replacement below
esc() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s/"/\&quot;/g' | sed 's/[&|]/\\&/g'; }
sed -e "s|{{TITLE}}|$(esc "$TITLE")|g" -e "s|{{DESC}}|$(esc "$DESC")|g" -e "s|{{BG}}|$BG|g" -e "s|{{INK}}|$INK|g" \
	-e "s|{{W}}|$W|g" -e "s|{{H}}|$H|g" -e "s|{{ORIENT}}|$ORIENT|g" tools/web_preview.html > "$OUT/index.html"
cp icon.png "$OUT/icon.png"
touch "$OUT/.nojekyll"
echo "web preview in $OUT ($TITLE, ${W}x${H})"
