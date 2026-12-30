#!/bin/sh
# Exercise both launchers and a user upgrade with isolated XDG directories.
set -eu
version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -n 1)
name="HompCord-$version-linux-x86_64"
(cd dist && sha256sum -c "$name.tar.gz.sha256")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tar -C "$work" -xzf "dist/$name.tar.gz"
export HOME="$work/Test User" XDG_BIN_HOME="$work/Test User/bin" XDG_DATA_HOME="$work/Test User/data"
export XDG_CACHE_HOME="$work/cache" XDG_CONFIG_HOME="$work/config"
cd "$work/$name"
sh install.sh
sh install.sh
desktop-file-validate "$XDG_DATA_HOME/applications/hompcord.desktop"
grep -Fx "Exec=\"$XDG_BIN_HOME/hompcord\" --demo" "$XDG_DATA_HOME/applications/hompcord.desktop"
"$XDG_BIN_HOME/hompcord" --version
sh install.sh --uninstall
test ! -e "$XDG_DATA_HOME/applications/hompcord.desktop"
test ! -e "$XDG_DATA_HOME/icons/hicolor/256x256/apps/hompcord.png"
test ! -e "$XDG_BIN_HOME/hompcord"
touch "$XDG_BIN_HOME/hompcord"
if sh install.sh --uninstall 2>/dev/null || sh install.sh 2>/dev/null; then exit 1; fi
test -f "$XDG_BIN_HOME/hompcord"
echo "Installation, upgrade, demo shortcut, removal and conflict checks passed."
