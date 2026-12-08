#!/bin/sh
# Usage: tools/build-suite.sh [-o <outdir>] [-n <notes-file>]
# Builds GaarForeverSuite-v<version>.zip (version from tools/suite/VERSION): one top-level folder
# per included addon, each identical to that addon's own release zip. Included = the hub plus every
# addons/Gaar*Forever with a same-named TOC, a ## Version and a CurseForge project id. Excludes
# GaarVanguard, GaarProbe and legacy folders. Prints the included list; writes release notes
# to the -n file. Default outdir: ./dist-suite (gitignored). Prints "ZIP=<path>" as last line.
set -e
REPO="$(cd "$(dirname "$0")/.." && pwd)"
. "$REPO/tools/lib-package.sh"
out="$REPO/dist-suite"; notes=""
while getopts o:n: o; do case $o in o) out="$OPTARG";; n) notes="$OPTARG";; *) exit 1;; esac; done
command -v jq >/dev/null || { echo "jq not found"; exit 1; }
suite="$(tr -d '\r \n' < "$REPO/tools/suite/VERSION")"
[ -n "$suite" ] || { echo "empty tools/suite/VERSION"; exit 1; }
mkdir -p "$out"; out="$(cd "$out" && pwd)"
stage="$out/staging"; rm -rf "$stage"; mkdir -p "$stage"
zip="$out/GaarForeverSuite-$suite.zip"; rm -f "$zip"
list=""; lines=""
for d in "$REPO"/addons/Gaar*Forever; do
  n="$(basename "$d")"; toc="$d/$n.toc"
  [ -f "$toc" ] || continue
  v="$(sed -n 's/^## Version: *//p' "$toc" | head -1 | tr -d '\r ')"
  [ -n "$v" ] || continue
  pid="$(jq -r --arg n "$n" '.[$n] // empty' "$REPO/tools/curseforge-projects.json")"
  [ -n "$pid" ] || continue
  stage_addon "$REPO/addons" "$n" "$stage"
  list="$list $n"; lines="$lines$n $v
"
done
[ -n "$list" ] || { echo "no addons included"; exit 1; }
zip_staging "$stage" "$zip" $list
rm -rf "$stage"
echo "Gaar Forever Suite $suite includes:"; printf '%s' "$lines" | sed 's/^/  /'
if [ -n "$notes" ]; then
  { echo "Gaar Forever Suite $suite"; echo
    printf '%s' "$lines" | sed 's/^\(.*\) \(.*\)$/- \1 \2/'
    echo; echo "Install either the Suite OR the individual addons, not both."; } > "$notes"
fi
echo "ZIP=$zip"
