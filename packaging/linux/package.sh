#!/bin/sh
# Run from the workspace root after cargo build --release --locked -p hompcord.
set -eu
version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -n 1)
name="HompCord-$version-linux-x86_64"
exe="${CARGO_TARGET_DIR:-target}/release/hompcord"
[ "$(uname -sm)" = "Linux x86_64" ]
[ "$("$exe" --version)" = "HompCord $version (Linux x86_64)" ]
mkdir -p dist
tmp=$(mktemp -d dist/.linux.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
stage="$tmp/$name"
mkdir "$stage"
install -m 755 "$exe" "$stage/hompcord"
install -m 644 media/hompcord.png "$stage/hompcord.png"
install -m 644 packaging/linux/hompcord.desktop "$stage/"
install -m 755 packaging/linux/install.sh "$stage/"
install -m 644 LICENSE LICENSE-MIT LICENSE-APACHE THIRD_PARTY_NOTICES.md VOICE-NOTICES.md packaging/linux/README.md "$stage/"
tar --owner=0 --group=0 --numeric-owner -C "$tmp" -czf "$tmp/$name.tar.gz" "$name"
mv "$tmp/$name.tar.gz" dist/
(cd dist && sha256sum "$name.tar.gz" > "$name.tar.gz.sha256")
echo "dist/$name.tar.gz"
