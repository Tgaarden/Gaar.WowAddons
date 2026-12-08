#!/bin/sh
# Usage: tools/release.sh <AddonName>     (the folder name, e.g. GaarBagsForever)
# Reads ## Version from addons/<AddonName>/<AddonName>.toc, then creates and pushes the tag
# <AddonName>-v<version>. The push triggers .github/workflows/release-addon.yml, which zips
# the addon folder (only that folder, no old-name bridge).
# "GaarForeverSuite" is special: version from tools/suite/VERSION, tag GaarForeverSuite-v<version>,
# handled by .github/workflows/release-suite.yml.
set -e
[ $# -eq 1 ] || { echo "usage: $0 <AddonName>"; exit 1; }
name="$1"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$name" = "GaarForeverSuite" ]; then
  # The suite has its own version in tools/suite/VERSION; release-suite.yml handles its tag.
  toc="$REPO/tools/suite/VERSION"
  [ -f "$toc" ] || { echo "no such file: $toc"; exit 1; }
  version="$(tr -d '\r \n' < "$toc")"
else
  toc="$REPO/addons/$name/$name.toc"
  [ -f "$toc" ] || { echo "no such addon: $toc"; exit 1; }
  version="$(sed -n 's/^## Version: *//p' "$toc" | head -1 | tr -d '\r ')"
fi
[ -n "$version" ] || { echo "no version in $toc"; exit 1; }
tag="$name-v$version"
cd "$REPO"
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "HEAD is not origin/main; release from an up-to-date main"; exit 1; }
git rev-parse -q --verify "refs/tags/$tag" >/dev/null && { echo "tag $tag already exists"; exit 1; }
prev="$(git tag --list "$name-v*" --sort=-v:refname | head -1)"
if [ "$name" = "GaarForeverSuite" ]; then
  notes="$(n="$(mktemp)"; sh tools/build-suite.sh -o "$(mktemp -d)" -n "$n" >/dev/null; cat "$n")"
else
  notes="$(git log --no-merges --format='- %s' ${prev:+$prev..}HEAD -- "addons/$name" | head -30)"
fi
git tag -a "$tag" -m "$name $version

$notes"
git push origin "$tag"
echo "pushed $tag"
