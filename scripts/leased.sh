# Sourced by a check on a real simulator (scripts/prompt.sh, scripts/log.sh),
# which sets $bin, $device and $runtime first: a pool of its own in $pool, and
# `lease`. The simulator it made is deleted as the check ends.
pool=$(mktemp -d "${TMPDIR:-/tmp}/simhangar-check.XXXXXX")
udid=""
holder=""
cleanup() {
    [ -z "$holder" ] || kill "$holder" 2>/dev/null || true
    if [ -n "$udid" ]; then
        xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
        xcrun simctl delete "$udid" >/dev/null 2>&1 || true
    fi
    rm -rf "$pool"
}
trap cleanup EXIT
trap 'exit 143' INT TERM
export XDG_DATA_HOME="$pool"

field() { sed -n "s/.*\"$1\":\([^,}]*\).*/\1/p" | tr -d '"'; }
# Leases the pool's one simulator, $udid, to a new process, $holder.
lease() {
    sleep 600 &
    holder=$!
    leased=$("$bin" lease --device "$device" ${runtime:+--runtime "$runtime"} --holder "$holder")
    now=$(printf '%s\n' "$leased" | field udid)
    [ -n "$now" ] && [ "$now" = "${udid:-$now}" ] || { echo "not the simulator leased: $leased" >&2; exit 1; }
    udid=$now
}
