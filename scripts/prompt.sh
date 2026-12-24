#!/bin/sh
# Checks, on a real simulator in a pool of its own, that a system prompt left
# standing never reaches the next lease: an app asks for the contacts, the
# lease ends with the prompt up, first by a release and then by its holder's
# death, and the next lease's screen is the home screen a release with no
# prompt left. A prompt that never came up fails it too: the
# second, after the release, comes up only if no refusal was left either. It deletes the simulator it made when it ends.
#
#   scripts/prompt.sh [<simhangar>] [iPhone|iPad|<device type>] [<runtime>]
#
# Prints one line of JSON, the release's time in it; exits 1 on a prompt left.
set -eu
bin=${1:-simhangar}
device=${2:-iPhone}
runtime=${3:-}
here=$(cd "$(dirname "$0")" && pwd)
pool=$(mktemp -d "${TMPDIR:-/tmp}/simhangar-prompt.XXXXXX")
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

xcrun swiftc -parse-as-library "$here/prompt.swift" -o "$pool/look" &
compiling=$!
app="$pool/Asker.app"
mkdir "$app"
xcrun --sdk iphonesimulator swiftc -parse-as-library -target "$(uname -m)-apple-ios17.0-simulator" \
    "$here/prompt.swift" -o "$app/Asker"
wait "$compiling"
plutil -create xml1 "$app/Info.plist"
for pair in CFBundleIdentifier=com.example.asker CFBundleName=Asker CFBundleExecutable=Asker \
    CFBundlePackageType=APPL CFBundleVersion=1 CFBundleShortVersionString=1.0 \
    NSContactsUsageDescription=Asked; do
    plutil -insert "${pair%%=*}" -string "${pair#*=}" "$app/Info.plist"
done
# Filling an iPad's screen too.
plutil -insert UIDeviceFamily -json '[1, 2]' "$app/Info.plist"
plutil -insert UILaunchScreen -json '{}' "$app/Info.plist"
codesign -s - "$app" 2>/dev/null

field() { sed -n "s/.*\"$1\":\([^,}]*\).*/\1/p" | tr -d '"'; }
# The simulator's screen, kept as $pool/$1.png.
screen() { xcrun simctl io "$udid" screenshot "$pool/$1.png" >/dev/null 2>&1; }
lease() {
    sleep 600 &
    holder=$!
    leased=$("$bin" lease --device "$device" ${runtime:+--runtime "$runtime"} --holder "$holder")
    now=$(printf '%s\n' "$leased" | field udid)
    [ -n "$now" ] && [ "$now" = "${udid:-$now}" ] || { echo "not the simulator leased: $leased" >&2; exit 1; }
    udid=$now
}
ask() {
    xcrun simctl install "$udid" "$app"
    xcrun simctl launch "$udid" com.example.asker >/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        screen asked
        [ "$("$pool/look" dimmed "$pool/asked.png")" != yes ] || return 0
        sleep 0.5
    done
    echo "the app's prompt never came up" >&2
    exit 1
}
# The next lease's screen, as it is handed over, is the home screen: after $1.
clear_after() {
    screen now
    differs=$("$pool/look" differs "$pool/home.png" "$pool/now.png")
    if [ "$differs" -gt 5 ]; then
        echo "after $1, $differs % of the next lease's screen is not the home screen" >&2
        exit 1
    fi
}

lease
"$bin" release "$udid" >/dev/null
kill "$holder"
lease
screen home
ask
released=$("$bin" release "$udid")
kill "$holder"
lease
clear_after "a release"
ask
kill "$holder"
lease
clear_after "its holder's death"
printf '{"device":"%s","udid":"%s","release_ms":%s,"lease_reset_ms":%s}\n' \
    "$device" "$udid" "$(printf '%s\n' "$released" | field ms)" "$(printf '%s\n' "$leased" | field ms)"
