#!/bin/bash
# Every module a target's sources import must be one of that target's
# declared dependencies in Package.swift.
#
# SwiftPM builds an undeclared import as long as some other target already
# pulled the module into the build, so neither `swift build` nor the tests
# notice one; it breaks later, when the target that pulled it in changes.
# facet drifted that way during the SwiftUI migration (FacetApp imported
# ThemeKit, the grid and rail targets imported sill's Palette / PaletteKit /
# Effects, the tests imported FacetCore — none declared, t-67hz). This check
# is what keeps it at zero; CI runs it (build.yml).
#
# The modules it can check are the package's own targets and every product
# some target depends on; Apple's SDK modules (AppKit, SwiftUI, Testing, …)
# are out of its reach and ignored. Read-only: it changes nothing.
#
#   scripts/check-target-deps.sh                 # reads `swift package dump-package`
#   scripts/check-target-deps.sh manifest.json   # reads a saved dump instead
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -gt 0 ]]; then
    manifest=$(cat "$1")
else
    manifest=$(swift package dump-package)
fi

known=$(jq -r '
    [.targets[].name]
    + [.targets[].dependencies[] | .product? // empty | .[0]]
    | unique[]' <<<"$manifest")
targets=$(jq '.targets | length' <<<"$manifest")
products=$(jq '[.targets[].dependencies[] | .product? // empty | .[0]] | unique | length' <<<"$manifest")
# A package with dependencies whose products all vanished from the parse
# means the dump format moved, not that nothing is checked: say so.
if [[ $(jq '.dependencies | length' <<<"$manifest") -gt 0 && $products -eq 0 ]]; then
    echo "error: no product dependency read from the manifest dump; has its format changed?" >&2
    exit 1
fi

status=0
while IFS=$'\t' read -r name type path deps; do
    if [[ $path == - ]]; then          # the default location
        if [[ $type == test ]]; then path="Tests/$name"; else path="Sources/$name"; fi
    fi
    # `import M`, `@testable import M`, `@_exported import M`, `import struct M.T`.
    imports=$(grep -rhoE '^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+((typealias|struct|class|enum|protocol|let|var|func)[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*' \
        --include='*.swift' "$path" | awk '{print $NF}' | sort -u || true)
    for module in $imports; do
        [[ $module == "$name" ]] && continue
        grep -qxF "$module" <<<"$known" || continue
        if ! grep -qxF "$module" <<<"${deps// /$'\n'}"; then
            echo "error: target $name ($path) imports $module but does not declare it in Package.swift" >&2
            status=1
        fi
    done
done < <(jq -r '
    .targets[]
    | [.name, .type, (.path // "-"),
       ([.dependencies[] | (.byName? // .target? // .product?) | .[0]] | join(" "))]
    | @tsv' <<<"$manifest")

if [[ $status -eq 0 ]]; then
    echo "check-target-deps: $targets targets, $products package products: every target declares what it imports"
fi
exit $status
