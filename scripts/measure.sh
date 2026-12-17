#!/bin/sh
# Measures simhangar's pool on this Mac, in a pool of its own: the time of a
# lease that creates its simulator, of a lease from a simulator shut down and
# from an idle one, of a release, and of a trimmed boot; and, 120 s after a
# restart (as tide-xcode's ADR 0043 measured, past a first boot's one-time
# work), the simulator's processes, their footprint summed (which counts
# shared memory more than once), their CPU and its log lines in 30 s. It
# deletes the simulator it made when it ends.
#
#   scripts/measure.sh [<simhangar>] [iPhone|iPad|<device type>] [<runtime>]
#
# Prints one line of JSON. Run it on a quiet host: the numbers time the
# simulator, and a loaded host boots slowly.
set -eu
bin=${1:-simhangar}
device=${2:-iPhone}
runtime=${3:-}
pool=$(mktemp -d "${TMPDIR:-/tmp}/simhangar-measure.XXXXXX")
sleep 7200 &
holder=$!
made=""
cleanup() {
    kill "$holder" 2>/dev/null || true
    for udid in $made; do
        xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
        xcrun simctl delete "$udid" >/dev/null 2>&1 || true
    done
    rm -rf "$pool"
}
trap cleanup EXIT
export XDG_DATA_HOME="$pool"

field() { sed -n "s/.*\"$1\":\([^,}]*\).*/\1/p" | tr -d '"'; }
now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000'; }

lease() {
    out=$("$bin" lease --device "$device" ${runtime:+--runtime "$runtime"} --holder "$holder")
    printf '%s\n' "$out" | grep -q '"udid"' || { echo "lease failed: $out" >&2; exit 1; }
    printf '%s\n' "$out"
}

# The simulator's processes: its launchd_sim and every process under it.
processes() {
    root=$(pgrep -f "launchd_sim .*Devices/$1/" | head -n 1)
    ps -axo pid=,ppid= | awk -v root="$root" '
        { parent[$1] = $2 }
        END {
            for (pid in parent) {
                p = pid
                while (p != "" && p != 1 && p != 0) {
                    if (p == root) { print pid; break }
                    p = parent[p]
                }
            }
        }'
}

leased=$(lease)
udid=$(printf '%s\n' "$leased" | field udid)
made="$udid"
new_ms=$(printf '%s\n' "$leased" | field ms)
"$bin" release "$udid" --idle 0 >/dev/null

off=$(lease)
off_ms=$(printf '%s\n' "$off" | field ms)

sleep 120
pids=$(processes "$udid")
count=$(printf "%s\n" "$pids" | grep -c . || true)
[ "$count" -gt 0 ] || { echo "no process runs under the launchd_sim of $udid" >&2; exit 1; }
args=$(printf '%s\n' "$pids" | sed 's/^/-p /' | tr '\n' ' ')
json="$pool/footprint.json"
# shellcheck disable=SC2086
footprint -f bytes --noCategories $args -j "$json" >/dev/null 2>&1 || true
bytes=$(plutil -extract processes json -o - "$json" 2>/dev/null |
    tr ',' '\n' | sed -n 's/.*"footprint":\([0-9]*\).*/\1/p' | awk '{ s += $1 } END { print s + 0 }')
cpu=$(ps -o %cpu= -p "$(printf '%s\n' "$pids" | paste -sd, -)" | awk '{ s += $1 } END { printf "%.1f", s }')
lines=$(xcrun simctl spawn "$udid" log show --last 30s --style compact 2>/dev/null | wc -l | tr -d ' ')

start=$(now_ms)
released=$("$bin" release "$udid" --idle 600)
release_ms=$(( $(now_ms) - start ))
release_said=$(printf '%s\n' "$released" | field ms)

idle=$(lease)
idle_ms=$(printf '%s\n' "$idle" | field ms)
"$bin" release "$udid" --idle 0 >/dev/null

start=$(now_ms)
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b >/dev/null
boot_ms=$(( $(now_ms) - start ))
xcrun simctl shutdown "$udid"

printf '{"device":"%s","runtime":"%s","udid":"%s","lease_new_ms":%s,"boot_ms":%s,"lease_off_ms":%s,"lease_idle_ms":%s,"release_ms":%s,"release_wall_ms":%s,"processes":%s,"footprint_bytes":%s,"cpu_percent":%s,"log_lines_30s":%s}\n' \
    "$device" "$(printf '%s\n' "$leased" | field runtime)" "$udid" "$new_ms" "$boot_ms" "$off_ms" "$idle_ms" "$release_said" "$release_ms" "$count" "$bytes" "$cpu" "$lines"
