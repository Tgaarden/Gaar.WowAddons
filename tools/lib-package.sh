#!/bin/sh
# Shared packaging logic, sourced by build-suite.sh and release-addon.yml, so the suite zip holds
# exactly what an addon's own release zip holds.
#   stage_addon <addons-dir> <AddonName> <staging-dir>   copy the addon folder to staging
#   zip_staging <staging-dir> <zip-path> <folder>...     zip the given top-level folders (no dotfiles)
stage_addon() {
  cp -R "$1/$2" "$3/$2"
}
zip_staging() {
  _dir="$1"; _zip="$2"; shift 2
  case "$_zip" in /*) ;; *) _zip="$PWD/$_zip";; esac
  (cd "$_dir" && zip -qr "$_zip" "$@" -x '*/.*')
}
