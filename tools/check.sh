#!/bin/sh
# Four checks, all worth running before a commit.
#
# 1. Syntax, with LuaJIT - Lua 5.1, the dialect the game runs.
# 2. TOCs: every Lua file an addon ships is listed in each of its TOCs, and every file a TOC
#    lists exists. A file missing from one flavour's TOC loads nowhere on that client.
# 4. Suite zip: build-suite.sh runs and the zip has a folder + TOC per included addon.
# 3. Scope. A local used above its own declaration is silently resolved as a global, which is
#    nil at runtime; the parser is perfectly happy with it. This reads the bytecode and lists
#    every global each file touches, so a helper of your own appearing there is the tell.
set -e

LUAJIT="${LUAJIT:-luajit}"
command -v "$LUAJIT" >/dev/null || { echo "luajit not found (brew install luajit)"; exit 1; }

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO/addons"

fail=0
for f in */*.lua */*/*.lua; do
    [ -f "$f" ] || continue
    if ! "$LUAJIT" -bl "$f" /dev/null 2>/dev/null; then
        echo "SYNTAX  $f"
        "$LUAJIT" -bl "$f" /dev/null 2>&1 | head -3
        fail=1
    fi
done
[ "$fail" -eq 0 ] && echo "syntax: all files parse"

tocfail=0
for toc in */*.toc; do
    dir=${toc%/*}
    listed=$(grep -v '^#' "$toc" | tr -d '\r' | grep -i '\.lua$' | sed 's|\\|/|g' | sort)
    actual=$(cd "$dir" && find . -name '*.lua' | sed 's|^\./||' | sort)
    if [ "$listed" != "$actual" ]; then
        echo "TOC     $toc does not list exactly the addon's Lua files"
        tocfail=1
    fi
done
[ "$tocfail" -eq 0 ] && echo "tocs: every TOC lists exactly its addon's Lua files"
[ "$tocfail" -eq 0 ] || fail=1

# 4. Suite: build-suite.sh runs, and its zip holds a folder + TOC for every included addon.
tmp="$(mktemp -d)"
if sh "$REPO/tools/build-suite.sh" -o "$tmp" >"$tmp/log" 2>&1; then
    zip="$(ls "$tmp"/GaarForeverSuite-*.zip)"
    suitefail=0
    for n in $(sed -n 's/^  \(Gaar[A-Za-z]*\) .*/\1/p' "$tmp/log"); do
        unzip -l "$zip" | grep -q " $n/$n\.toc\$" || { echo "SUITE   $zip lacks $n/$n.toc"; suitefail=1; }
    done
    [ -n "$(sed -n 's/^  \(Gaar[A-Za-z]*\) .*/\1/p' "$tmp/log")" ] || { echo "SUITE   no addons included"; suitefail=1; }
    [ "$suitefail" -eq 0 ] && echo "suite: zip has a folder and TOC for every included addon"
    [ "$suitefail" -eq 0 ] || fail=1
else
    echo "SUITE   build-suite.sh failed"; cat "$tmp/log"; fail=1
fi
rm -rf "$tmp"

echo
echo "globals touched per file - anything here should be a real WoW API, a Lua builtin,"
echo "or a Gaar* global this suite exports on purpose:"
for f in */*.lua */*/*.lua; do
    [ -f "$f" ] || continue
    echo "--- $f"
    "$LUAJIT" -bl "$f" 2>&1 \
      | awk '/^[0-9]+ *(=>)? *G(GET|SET)/ { if (match($0, /; "[^"]+"/)) print substr($0, RSTART+3, RLENGTH-4) }' \
      | sort -u | tr '\n' ' '
    echo
done

exit $fail
