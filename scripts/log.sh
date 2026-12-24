#!/bin/sh
# Checks, on a real simulator in a pool of its own, that no text logged in one
# lease is in the simulator's log at the next: a program logs a marker, seen
# in `log show`, and the lease ends, first by a release and then by its
# holder's death. The store's files are compressed, so that none is the last
# lease's is read from when each was made. The next lease's log must take a
# marker again. It deletes the simulator it made when it ends.
#
#   scripts/log.sh [<simhangar>] [iPhone|iPad|<device type>] [<runtime>]
#
# Prints one line of JSON, the release's time in it; exits 1 on a text left.
set -eu
bin=${1:-simhangar}
device=${2:-iPhone}
runtime=${3:-}
here=$(cd "$(dirname "$0")" && pwd)
. "$here/leased.sh"

xcrun --sdk iphonesimulator swiftc -target "$(uname -m)-apple-ios17.0-simulator" \
    "$here/log.swift" -o "$pool/typist"

# How many lines of the simulator's whole log hold $1.
logged() {
    xcrun simctl spawn "$udid" log show --info --debug --style compact >"$pool/shown" 2>"$pool/said" ||
        { echo "log show failed: $(cat "$pool/said")" >&2; exit 1; }
    grep -c "$1" "$pool/shown" || true
}
# Logs $1 and waits until `log show` has it.
type_text() {
    xcrun simctl spawn "$udid" "$pool/typist" "$1"
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        [ "$(logged "$1")" = 0 ] || return 0
        sleep 0.5
    done
    echo "$1 never came up in the log" >&2
    exit 1
}
# Nothing of $1, logged before the file $pool/ended was made, is left: after $2.
gone_after() {
    lines=$(logged "$1")
    [ "$lines" = 0 ] || { echo "after $2, $lines lines of the next lease's log hold $1" >&2; exit 1; }
    data=$(xcrun simctl getenv "$udid" HOME)
    left=$(find "$data"/var/db/diagnostics* -type f ! -newerBm "$pool/ended")
    [ -z "$left" ] || { echo "after $2, files of the last lease's log are left: $left" >&2; exit 1; }
    plain=$(grep -rl "$1" "$data/var" "$HOME/Library/Logs/CoreSimulator/$udid" || true)
    [ -z "$plain" ] || { echo "after $2, $1 is left in $plain" >&2; exit 1; }
}

lease
type_text first-secret
: >"$pool/ended"
released=$("$bin" release "$udid")
kill "$holder"
lease
gone_after first-secret "a release"
type_text second-secret
: >"$pool/ended"
kill "$holder"
lease
gone_after second-secret "its holder's death"
type_text third-secret
printf '{"device":"%s","udid":"%s","release_ms":%s,"lease_reset_ms":%s}\n' \
    "$device" "$udid" "$(printf '%s\n' "$released" | field ms)" "$(printf '%s\n' "$leased" | field ms)"
