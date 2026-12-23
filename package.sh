#!/bin/bash
# Canonical standard file managed by fleet-sync (.github/workflows/fleet-sync.yml).
# Do NOT edit per-repo copies — edit THIS file; fleet-sync propagates it to every
# owned, non-fork, non-archived repo whose ROOT carries both an app.vars and an
# Info.plist (the probe on its MANIFEST entry). Synced to: package.sh
#
# Build this app's release binary, then assemble, version and sign its bundle.
#
#   ./package.sh         <APP>.app, with the bundle id in Info.plist
#   ./package.sh --dev   <APP>-dev.app, with that id plus .dev
#
#   RELEASE_TAG   the release this build is for; without it, git describe answers
#   CODESIGN_ID   the signing identity, "-" for ad-hoc; without it, the name in
#                 .signing-id (setup-signing-cert.sh writes it), else ad-hoc
#
# Exits 2 on an unknown argument, or when app.vars does not name the app; any
# other failure is that of the command that failed.
#
# The names come from the app.vars beside this script, read at run time, so every
# app carries the same bytes: APP is the bundle, EXE the executable (Info.plist's
# CFBundleExecutable), and ICON the path of the .icns file.
#
# The dev bundle has an id of its own, so that macOS (TCC) keeps its permissions
# apart from those of an installed release. Both flavors hold the same binary.

set -euo pipefail
cd "$(dirname "$0")"

usage="usage: $0 [--dev]"
dev=0
case "$#:${1:-}" in
    0:) ;;
    1:--dev) dev=1 ;;
    1:-h|1:--help) echo "$usage"; exit 0 ;;
    *) echo "$usage" >&2; exit 2 ;;
esac

if [ ! -r app.vars ]; then
    echo "package.sh: $PWD/app.vars is missing — it names this app (APP=…, EXE=…) and its icon (ICON=…)" >&2
    exit 2
fi
# Cleared first, so that a value exported by the caller cannot stand in for one
# that app.vars lacks.
APP=
EXE=
ICON=
# shellcheck source=/dev/null
. ./app.vars
if [ -z "$APP" ] || [ -z "$EXE" ] || [ -z "$ICON" ]; then
    echo "package.sh: $PWD/app.vars must set APP, EXE and ICON" >&2
    exit 2
fi

# CI builds a draft release before its tag exists in git, and there git describe
# names the previous release (measured 2026-09-25: the draft of halo v4.1.0 held
# an app that said 4.0.0-34-g1b9aaf7). The version in the committed Info.plist is
# the last resort, for a tree without tags.
version="${RELEASE_TAG:-$(git describe --tags --dirty 2>/dev/null || true)}"
version="${version#v}"
[ -n "$version" ] || version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"

# The binary carries the version as well: started through a symlink, as Homebrew's
# bin/ does, it does not find its bundle, and Bundle.main reads this plist instead.
# The version is in the file's name because SwiftPM's native build system links
# again only when the arguments change, not when the file does (measured with
# Swift 6.4.2, 2026-12-23).
embedded="$PWD/.build/version/$version.plist"
rm -rf .build/version
mkdir -p .build/version
plutil -create xml1 "$embedded"
plutil -insert CFBundleShortVersionString -string "$version" "$embedded"

swift build -c release \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$embedded"

bundle="$APP.app"
[ "$dev" = 0 ] || bundle="$APP-dev.app"
plist="$bundle/Contents/Info.plist"
rm -rf "$bundle"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp Info.plist "$plist"
cp ".build/release/$EXE" "$bundle/Contents/MacOS/$EXE"
cp "$ICON" "$bundle/Contents/Resources/$(plutil -extract CFBundleIconFile raw Info.plist).icns"

# No SwiftPM resource bundle goes into the app: since sill 9.0.0 no dependency
# builds one. Do not copy .build/release/*.bundle here. SwiftPM leaves a bundle
# that an earlier build produced in the build directory, and CI restores that
# directory from its cache: the glob put sill 8.9.2's sill_ThemeKit.bundle into the
# Facet.zip of a v8.0.0 draft (facet#501, 2026-12-09). If a dependency ships a
# bundle again, copy that one by name into Contents/Resources, before codesign,
# which rejects a bundle at the app's root.

plutil -replace CFBundleShortVersionString -string "$version" "$plist"
if [ "$dev" = 1 ]; then
    id="$(plutil -extract CFBundleIdentifier raw Info.plist)"
    plutil -replace CFBundleIdentifier -string "$id.dev" "$plist"
    plutil -replace CFBundleName -string "$EXE (dev)" "$plist"
    plutil -replace CFBundleDisplayName -string "$EXE (dev)" "$plist"
    # The texts of the permission dialogs name the app too.
    for key in $(/usr/libexec/PlistBuddy -c Print "$plist" | sed -n 's/^ *\(NS[A-Za-z]*UsageDescription\) = .*/\1/p'); do
        text="$(plutil -extract "$key" raw "$plist")"
        plutil -replace "$key" -string "${text/$EXE/$EXE (dev)}" "$plist"
    done
fi

# A failure stops here instead of falling back to ad-hoc: macOS would drop the
# permissions granted to the app, and the app would look broken.
identity="${CODESIGN_ID:-}"
if [ -z "$identity" ] && [ -f .signing-id ]; then identity="$(cat .signing-id)"; fi
identity="${identity:--}"
if ! codesign --force --sign "$identity" "$bundle"; then
    if [ "$identity" != - ]; then
        echo "package.sh: cannot sign $bundle as \"$identity\". Run ./setup-signing-cert.sh in a terminal, or build with CODESIGN_ID=- to sign ad-hoc." >&2
    fi
    exit 1
fi

echo "built $bundle $version (signed: $identity)"
echo "launch: open $bundle   |   quit: ./stop.sh"
