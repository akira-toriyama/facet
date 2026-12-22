#!/bin/bash
# Canonical standard file managed by fleet-sync (.github/workflows/fleet-sync.yml).
# Do NOT edit per-repo copies — edit THIS file; fleet-sync propagates it to every
# owned, non-fork, non-archived repo whose ROOT carries an app.vars (the probe on
# its MANIFEST entry). Synced to: setup-signing-cert.sh
#
# Create this app's persistent self-signed code-signing identity in the login
# keychain, so that a permission granted to the app outlives the next build or
# upgrade: macOS (TCC) ties a grant to the signing identity, and an ad-hoc
# signature is a new identity every time.
#
#   ./setup-signing-cert.sh [--dry-run] [--silent]
#
#   --dry-run   say what would change, and change nothing
#   --silent    don't tee the output to /tmp/setup-signing-cert-<EXE>.log
#
# Run it once, in a terminal: macOS asks for the login password so that codesign
# can use the key. Running it again asks for nothing and changes nothing.
#
# Exits 0 when codesign can use the identity (or after --dry-run); 1 when it
# cannot yet; 2 on an unknown option, or when app.vars does not name the app.
#
# The names come from the app.vars beside this script, read at run time, so every
# app carries the same bytes: EXE is the executable, and SIGNING_CN the identity.
#
# A Homebrew formula signs ad-hoc and never runs this script, because an install
# cannot reach the login keychain (homebrew-tap#41). It ships the script and
# app.vars side by side under share/<EXE>/, for the user to run.

set -euo pipefail
cd "$(dirname "$0")"

DRY_RUN=0
SILENT=0
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --silent)  SILENT=1 ;;
        -h|--help) echo "usage: $0 [--dry-run] [--silent]"; exit 0 ;;
        *) echo "setup-signing-cert.sh: unknown option \"$arg\" (try --dry-run / --silent)" >&2; exit 2 ;;
    esac
done

if [ ! -r app.vars ]; then
    echo "setup-signing-cert.sh: $PWD/app.vars is missing — it names this app (EXE=…) and its signing identity (SIGNING_CN=…)" >&2
    exit 2
fi
# Cleared first, so that a value exported by the caller cannot stand in for one
# that app.vars lacks.
EXE=
SIGNING_CN=
# shellcheck source=/dev/null
. ./app.vars
if [ -z "$EXE" ] || [ -z "$SIGNING_CN" ]; then
    echo "setup-signing-cert.sh: $PWD/app.vars must set both EXE and SIGNING_CN" >&2
    exit 2
fi

# A second run of this script behind a pipe, not `exec > >(tee …)`: the shell does
# not wait for that tee, and `ssh -t` lost the last line.
if [ "$SILENT" = 0 ]; then
    "./${0##*/}" --silent "$@" 2>&1 | tee "/tmp/setup-signing-cert-$EXE.log"
    exit
fi

KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
PARTITIONS="apple-tool:,apple:,codesign:"

# `security import` leaves the key's partition list at `apple-tool:`, which keeps
# codesign out: the first signature fails with errSecInternalComponent over ssh
# and stops at a SecurityAgent dialog in a GUI session, where an unattended build
# hangs (chord#237: Tart VM, macOS 26.5, 2026-11-07).
#
# A keychain locked in this session shows no partition_id entry, which reads as
# "no". No early exit in the awk: closing the pipe would SIGPIPE security, and
# pipefail would turn that into "no".
key_allows_codesign() {
    security dump-keychain -a "$KEYCHAIN" 2>/dev/null | awk -v cn="$SIGNING_CN" '
        /^keychain: /                             { key = 0; named = 0 }
        /^class: 0x00000010/                      { key = 1 }
        index($0, "0x00000001 <blob>=\"" cn "\"") { named = 1 }
        /authorizations .*: partition_id/         { list = 1; next }
        list && /description: / {
            if (key && named) { seen = 1; if ($0 !~ / apple:(,|$)/) missing = 1 }
            list = 0
        }
        END { exit !(seen && !missing) }
    '
}

# The partition list takes the keychain's password (security(1)'s -k is deprecated).
# security prompts on /dev/tty and reads it there, whatever stdin and stderr are, so
# neither they nor the tee above matter (Tart VM, macOS 26.5, 2026-12-22).
need_terminal() {
    if ! (: </dev/tty) 2>/dev/null; then
        echo "codesign cannot use a \"$SIGNING_CN\" key until you enter your login password: run this script in a terminal." >&2
        exit 1
    fi
}

# -l because without it the list of every signing key in the keychain is replaced.
# A wrong password exits 1 and changes nothing, so a run that finds the identity
# present still has to come through here.
allow_codesign() {
    need_terminal
    echo "macOS asks for your login password once, so that codesign can use the \"$SIGNING_CN\" key without a dialog."
    if ! security set-key-partition-list -S "$PARTITIONS" -s -l "$SIGNING_CN" "$KEYCHAIN" >/dev/null; then
        echo "codesign cannot use the \"$SIGNING_CN\" key yet: run this script again with your login password." >&2
        exit 1
    fi
}

# In a checkout the build scripts read the identity's name from .signing-id. The
# share/ directory of a Homebrew install has no build to read it.
finish() {
    if [ -f Package.swift ]; then
        printf '%s' "$SIGNING_CN" > .signing-id
        echo "next: rebuild the app; the build signs it with this identity."
    else
        echo "next: sign the installed app with this identity; \`brew info $EXE\` shows the command."
    fi
}

# find-certificate, because an untrusted self-signed cert does not appear in
# `find-identity -v -p codesigning`. A guard on that list would never trip, and
# every run would add a cert with the same CN until `codesign --sign` calls the
# name ambiguous. Certs that such a guard left behind are collapsed to one.
#
# -c also matches a longer CN that contains this one, so the label is compared in
# full: collapsing would otherwise delete someone else's cert (seen in a Tart VM,
# 2026-12-22).
hashes="$(security find-certificate -a -c "$SIGNING_CN" -Z "$KEYCHAIN" 2>/dev/null \
    | awk -v cn="$SIGNING_CN" '
        /^SHA-1 hash:/                          { hash = $3 }
        index($0, "\"labl\"<blob>=\"" cn "\"") { print hash }' || true)"
count="$(printf '%s\n' "$hashes" | grep -c . || true)"

if [ "$count" -gt 0 ]; then
    if [ "$DRY_RUN" = 1 ]; then
        if [ "$count" -gt 1 ]; then
            echo "[dry-run] found $count \"$SIGNING_CN\" certs; would collapse them to one"
        fi
        if key_allows_codesign; then
            echo "[dry-run] identity present: $SIGNING_CN; codesign can use its key; no keychain change"
        else
            echo "[dry-run] identity present: $SIGNING_CN; codesign cannot use its key yet; would set the"
            echo "[dry-run] key's partition list to $PARTITIONS (asks for your login password)"
        fi
        exit 0
    fi
    if [ "$count" -gt 1 ]; then
        echo "found $count \"$SIGNING_CN\" certs; collapsing them to one"
        printf '%s\n' "$hashes" | tail -n +2 | while read -r hash; do
            security delete-certificate -Z "$hash" "$KEYCHAIN" >/dev/null 2>&1 || true
        done
    fi
    echo "identity present: $SIGNING_CN"
    key_allows_codesign || allow_codesign
    finish
    exit 0
fi

if [ "$DRY_RUN" = 1 ]; then
    echo "[dry-run] no \"$SIGNING_CN\" identity; would create a self-signed code-signing cert,"
    echo "[dry-run] import it into $KEYCHAIN, and set its key's"
    echo "[dry-run] partition list to $PARTITIONS (asks for your login password)"
    exit 0
fi

# Before the import, so that a run nobody can answer leaves the keychain alone.
need_terminal

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# /usr/bin's, a LibreSSL every Mac has, never PATH's: an OpenSSL 3+ needs -legacy
# for the pkcs12 options below, and a LibreSSL refuses that flag (chord#238). Its
# chatter shows only when it fails.
openssl_quiet() {
    /usr/bin/openssl "$@" >"$TMP/openssl.log" 2>&1 || {
        cat "$TMP/openssl.log" >&2
        exit 1
    }
}

cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = $SIGNING_CN
[v3]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

openssl_quiet req -x509 -newkey rsa:2048 -nodes \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
    -days 3650 -config "$TMP/cert.cnf"

# SHA-1 MAC, 3DES and a password: without them `security import` fails with "MAC
# verification failed". The .p12 is deleted with $TMP, so its weak crypto and
# known password do not matter.
openssl_quiet pkcs12 -export -macalg sha1 \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES \
    -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/id.p12" -passout "pass:$EXE" -name "$SIGNING_CN"

# -A opens the key's ACL to any app; codesign still needs allow_codesign.
security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$EXE" -A >/dev/null
echo "created identity: $SIGNING_CN"
allow_codesign
finish
