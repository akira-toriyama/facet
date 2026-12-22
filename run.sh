#!/bin/zsh
# Build + launch a facet .app bundle locally. Defaults to release
# (Facet.app, com.facet.app) — the bundle you'd actually use day
# to day. ``--dev`` builds the parallel Facet-dev.app
# (com.facet.app.dev) for verification alongside a Homebrew
# install without TCC grant collisions.
#
#   ./run.sh          release → Facet.app (FACET_DEBUG on)
#   ./run.sh --dev    dev     → Facet-dev.app (FACET_DEBUG on)
#
# Always kills any currently-running facet first (via stop.sh) so
# the new bundle takes over cleanly. Quit later: ``./stop.sh`` or
# ``facet daemon --quit``.
set -e
cd "$(dirname "$0")"

MODE=""
APP="Facet.app"
if [[ "${1:-}" == "--dev" ]]; then
    MODE="--dev"
    APP="Facet-dev.app"
fi

./package.sh $MODE
./stop.sh
sleep 0.5

# run.sh is the local dev/debug launcher → always set FACET_DEBUG so
# /tmp/facet.log gets the verbose lines (incl. `gate=` / `exclude=`
# window-classification decisions). There is no `--debug` CLI flag:
# debug is env-var-triggered, so a brew / raw `open Facet.app` stays
# quiet. `open` doesn't inherit the calling shell's environment
# (Launch Services starts the .app in its own context), so it goes
# via --env. (run.sh used to forward FACET_BACKEND the same way; that
# switch went with the rift adapter in v2.0.0 and native is the only
# backend, so there is nothing left to forward.)
open "./$APP" --env FACET_DEBUG=1
echo "$APP launched. Grant Accessibility + Screen Recording on first run."
