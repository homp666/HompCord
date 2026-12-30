#!/bin/sh
# Installs HompCord for you only (no root needed): the program in ~/.local/bin,
# plus a launcher, demo shortcut and icon. Re-run to update.
# `./install.sh --uninstall` removes it again.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
bin="${XDG_BIN_HOME:-$HOME/.local/bin}"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
icon="$data/icons/hicolor/256x256/apps/hompcord.png"
entry="$data/applications/hompcord.desktop"
record="$data/hompcord/install-path"
case "${1:-}" in
    ""|--uninstall) ;;
    *) echo "Usage: sh install.sh [--uninstall]" >&2; exit 2 ;;
esac
case "$bin" in
    /*) ;;
    *) echo "XDG_BIN_HOME must be an absolute path" >&2; exit 1 ;;
esac
case "$bin" in
    *[!a-zA-Z0-9_./[:blank:]-]*)
        echo "Set XDG_BIN_HOME to an absolute path without special characters." >&2; exit 1 ;;
esac

if [ "${1:-}" = "--uninstall" ]; then
    if [ ! -f "$record" ] || [ "$(cat "$record")" != "$bin/hompcord" ]; then
        echo "No user installation recorded for $bin/hompcord." >&2
        exit 1
    fi
    rm -f "$bin/hompcord" "$entry" "$icon" "$record"
    rmdir "$(dirname "$record")" 2>/dev/null || true
    echo "HompCord is uninstalled. Your settings and login stay in ~/.config/hompcord,"
    echo "~/.cache/hompcord and your keyring until you delete them."
    exit 0
fi

if [ -e "$bin/hompcord" ] && [ "$(cat "$record" 2>/dev/null || true)" != "$bin/hompcord" ]; then
    echo "$bin/hompcord already exists outside this installer." >&2
    exit 1
fi
"$here/hompcord" --version || {
    echo "Check the shared libraries listed in README.md." >&2
    exit 1
}

# The names on the session bus, running and startable. Prints nothing when
# there is no session bus to ask (over SSH, under sudo) or nothing to ask it with.
bus_names() {
    [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || [ -S "${XDG_RUNTIME_DIR:-}/bus" ] || return 0
    for method in ListNames ListActivatableNames; do
        if command -v dbus-send >/dev/null 2>&1; then
            dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus "org.freedesktop.DBus.$method" 2>/dev/null || true
        elif command -v gdbus >/dev/null 2>&1; then
            gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus --method "org.freedesktop.DBus.$method" 2>/dev/null || true
        fi
    done
}

# Desktops whose app menu only watches folders that existed when you logged
# in (LXQt's, for one) show a new menu folder's entries after the next login.
new_menu_folder=
[ -d "$(dirname "$entry")" ] || new_menu_folder=1

mkdir -p "$bin" "$(dirname "$icon")" "$(dirname "$entry")" "$(dirname "$record")"
# Copied beside the old program and renamed over it, which works while
# HompCord is running (it carries on with the old one until it restarts).
install -m 755 "$here/hompcord" "$bin/.hompcord.new"
mv -f "$bin/.hompcord.new" "$bin/hompcord"
printf '%s\n' "$bin/hompcord" > "$record"
install -m 644 "$here/hompcord.png" "$icon"
sed "s|^Exec=hompcord|Exec=\"$bin/hompcord\"|" "$here/hompcord.desktop" > "$entry"
chmod 644 "$entry"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q "$(dirname "$entry")" || true

echo "HompCord is installed: find it in your app menu, or run $bin/hompcord"
echo "To update, quit HompCord and run install.sh from the new release."
if [ -n "$new_menu_folder" ]; then
    echo "If it isn't in your app menu yet, log out and back in."
fi

# HompCord keeps the login in the desktop's keyring (the Secret Service, which
# GNOME Keyring and KDE Wallet provide). Without one, every start asks for a login.
names=$(bus_names)
if [ -n "$names" ] && ! printf '%s\n' "$names" | grep -q 'org\.freedesktop\.secrets'; then
    echo
    echo "No keyring is running, so HompCord can't save your login and will ask you to"
    echo "log in every time it starts. Install one, then log out and back in:"
    echo
    if command -v apt-get >/dev/null 2>&1; then
        echo "    sudo apt install gnome-keyring libpam-gnome-keyring"
    else
        echo "    GNOME Keyring (gnome-keyring) or KDE Wallet, from your package manager"
    fi
fi
