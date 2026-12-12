#!/bin/sh
# Canonical standard file managed by fleet-sync (.github/workflows/fleet-sync.yml).
# Do NOT edit per-repo copies — edit THIS file; fleet-sync propagates it to every
# owned, non-fork, non-archived repo whose ROOT carries an app.vars (the probe on
# its MANIFEST entry). Synced to: stop.sh
#
# Stop every running instance of this repo's app: a release or dev bundle, a
# SwiftPM build, or an installed binary. Safe when nothing runs.
#
#   ./stop.sh
#
# Exits 0 when no instance is left; 1 when one still runs about 2 s after TERM,
# or a new one started meanwhile; 2 when it cannot tell (no app.vars, no EXE in
# it, or ps failed).
#
# The executable's name is EXE in the app.vars beside this script, read at run
# time, so every app carries the same bytes. It is read from the script's own
# directory, never from the caller's cwd.
#
# An instance is a process whose comm is EXE or ends in /EXE. Matching is never
# on the command line: a shell whose command line only mentions the app
# (`./run.sh && .build/release/facet query`) must be neither killed nor counted
# as a survivor. The old `ps aux | grep` check counted the calling shell, so
# run.sh's `set -e` stopped between the kill and the relaunch (facet#214). On
# macOS comm is argv[0] as the launcher passed it, not a resolved path (measured
# 2026-12-11), so a bundle, a SwiftPM build, an installed symlink, a PATH lookup
# (the bare name) and a relative launch (`./facet`) all match. Not ucomm, the
# executable file's name: ucomm still names a zombie, whose comm reads <defunct>.

set -e
cd "$(dirname "$0")"

if [ ! -r app.vars ]; then
    echo "stop.sh: $PWD/app.vars is missing — it names this app's executable (EXE=…)" >&2
    exit 2
fi
# Cleared first, so that an EXE exported by the caller cannot stand in for one
# that app.vars lacks.
EXE=
# shellcheck source=/dev/null
. ./app.vars
if [ -z "$EXE" ]; then
    echo "stop.sh: $PWD/app.vars sets no EXE" >&2
    exit 2
fi

# Prints "<pid> <comm>" for every running instance. `read` leaves everything
# after the PID in $comm, so a path with spaces stays whole. "$EXE" is quoted in
# the patterns so that it matches only itself.
instances() {
    table="$(ps -axo pid=,comm=)" || {
        echo "stop.sh: ps failed, so which $EXE instances run is unknown" >&2
        return 2
    }
    printf '%s\n' "$table" | while read -r pid comm; do
        case "$comm" in
            "$EXE"|*/"$EXE") echo "$pid $comm" ;;
        esac
    done
}

running="$(instances)" || exit 2
if [ -z "$running" ]; then
    echo "killed: all $EXE instances (none running)"
    exit 0
fi
signaled="$(printf '%s\n' "$running" | cut -d' ' -f1)"
printf '%s\n' "$signaled" | xargs kill 2>/dev/null || true

# Give TERM a moment: at most ~2 s, and no longer than the table takes to clear.
running="$(instances)" || exit 2
tries=0
while [ -n "$running" ] && [ "$tries" -lt 10 ]; do
    sleep 0.2
    running="$(instances)" || exit 2
    tries=$((tries + 1))
done
if [ -z "$running" ]; then
    echo "killed: all $EXE instances"
    exit 0
fi

# A pid that TERM never reached started during the wait: something relaunches
# the app, such as a launchd job with KeepAlive. TERM again would only restart it.
sig=" $(printf '%s' "$signaled" | tr '\n' ' ') "
survived="$(printf '%s\n' "$running" | awk -v sig="$sig" 'index(sig, " " $1 " ")')"
relaunched="$(printf '%s\n' "$running" | awk -v sig="$sig" '!index(sig, " " $1 " ")')"
if [ -n "$survived" ]; then
    echo "warning: some $EXE instances survived TERM:" >&2
    printf '%s\n' "$survived" >&2
fi
if [ -n "$relaunched" ]; then
    echo "warning: $EXE started again under a new pid — something relaunches it, such as a brew service or a LaunchAgent with KeepAlive; stop that, then run stop.sh again:" >&2
    printf '%s\n' "$relaunched" >&2
fi
exit 1
