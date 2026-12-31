#!/bin/sh
# Installs HompCord from the .dmg as someone would and starts it twice: signed
# out (Discord's login page in the window) and in demo mode. A screenshot and
# the log of each go to dist/smoke. Fails if HompCord quits or panics.
# Run on a Mac from the repository root, after package.sh.
set -eu

dmg=$(ls dist/HompCord-*-macos-universal.dmg | head -n 1)
out=dist/smoke
work=$(mktemp -d)
mount="$work/mount"
app="$work/HompCord.app"
mkdir "$mount"
attached=0
pid=""
cleanup() {
    if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; fi
    if [ "$attached" = 1 ]; then hdiutil detach "$mount" >/dev/null || return; fi
    rm -rf "$work"
}
trap cleanup EXIT
export HOME="$work/profile"
mkdir -p "$HOME"
mkdir -p "$out"

plutil -lint packaging/macos/Info.plist
hdiutil attach "$dmg" -nobrowse -readonly -mountpoint "$mount" >/dev/null
attached=1
ditto "$mount/HompCord.app" "$app"
hdiutil detach "$mount" >/dev/null
attached=0
codesign --verify --strict --verbose=1 "$app"
lipo "$app/Contents/MacOS/hompcord" -verify_arch arm64 x86_64
echo "architectures: $(lipo -archs "$app/Contents/MacOS/hompcord")"

system_profiler SPDisplaysDataType | grep -E "Chipset Model|Metal|Resolution" || true

# Processor time process $1 has used, in seconds (ps prints [h:]m:ss.cc).
cpu_seconds() {
    ps -o time= -p "$1" | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'
}

# start <name> [flag]: run HompCord for 30 seconds (its OpenGL renderer goes to
# the log), measure the last 10, then screenshot and stop it.
start() {
    RUST_LOG="info,hompcord=debug,egui_glow::painter=debug" "$app/Contents/MacOS/hompcord" ${2:-} >"$out/$1.log" 2>&1 &
    pid=$!
    sleep 20
    before=$(cpu_seconds "$pid")
    sleep 10
    after=$(cpu_seconds "$pid")
    if [ "$1" = demo ] && [ "${GITHUB_ACTIONS:-}" = true ]; then
        screencapture -x "$out/demo.png" || echo "no demo screenshot"
    fi
    if ! kill -0 "$pid" 2>/dev/null || grep -q "panicked" "$out/$1.log"; then
        echo "HompCord ($1) quit or panicked:"
        tail -n 60 "$out/$1.log"
        return 1
    fi
    cpu=$(echo "$before $after" | awk '{ printf "%.1f", ($2 - $1) * 10 }')
    ps -o rss= -p "$pid" | awk -v name="$1" -v cpu="$cpu" '{ printf "%s: %d MB resident, %s%% of a core over the last 10 s\n", name, $1 / 1024, cpu }'
    grep -E "opengl (version|renderer)" "$out/$1.log" || true
    kill "$pid"
    wait "$pid" || true
    pid=""
}

start login
start demo --demo
