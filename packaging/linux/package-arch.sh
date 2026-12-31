#!/bin/sh
# Build for the local Arch x86_64 system without installing or elevating.
set -eu
version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -n 1)
release=$(sed -n 's/^pkgrel=//p' packaging/linux/PKGBUILD.in)
archive="HompCord-$version-linux-x86_64.tar.gz"
(cd dist && sha256sum -c "$archive.sha256")
sum=$(sha256sum "dist/$archive" | cut -d' ' -f1)
out="$PWD/dist"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "dist/$archive" "$work/"
sed -e "s/^pkgver=.*/pkgver=$version/" -e "s/RELEASE_SHA256/$sum/" packaging/linux/PKGBUILD.in > "$work/PKGBUILD"
# makepkg normally embeds the entire workstation inventory in .BUILDINFO.
# For a prebuilt binary, record only the direct dependencies and packaging tools.
# Package checks (-T) still go to the real pacman unchanged.
cat > "$work/build-pacman" <<'EOF'
#!/bin/bash
if [[ "$#" == 1 && "$1" == -Qi ]]; then
    source "$PKG_DIR/PKGBUILD"
    exec /usr/bin/pacman -Qi pacman fakeroot "${depends[@]%%[<>=]*}"
fi
exec /usr/bin/pacman "$@"
EOF
chmod +x "$work/build-pacman"
(cd "$work" && PKG_DIR="$work" PACMAN="$work/build-pacman" PACKAGER="homp666 <homp666@users.noreply.github.com>" makepkg --noconfirm --nosign)
pkg="hompcord-$version-$release-x86_64.pkg.tar.zst"
cp "$work/$pkg" "$out/"
(cd "$out" && sha256sum "$pkg" > "$pkg.sha256")
