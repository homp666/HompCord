#!/usr/bin/env bash
set -euo pipefail

# Build HompCord for iOS (native SwiftUI + Rust homp_ffi staticlib).
# Usage:
#   ./scripts/build-ios.sh device   # builds unsigned HompCord.ipa for arm64 iPhone (default)
#   ./scripts/build-ios.sh sim      # builds iOS Simulator .app for host arch (x86_64 or arm64)

MODE="${1:-device}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IOS_DIR="$ROOT_DIR/apps/ios"
FRAMEWORKS_DIR="$IOS_DIR/Frameworks"
OUT_DIR="$ROOT_DIR/build/ios"

if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "$HOME/Downloads/Xcode.app/Contents/Developer" ]; then
  export DEVELOPER_DIR="$HOME/Downloads/Xcode.app/Contents/Developer"
fi

if [ -n "${DEVELOPER_DIR:-}" ]; then
  export LIBCLANG_PATH="${LIBCLANG_PATH:-$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/lib}"
fi

XCODEGEN_BIN="${XCODEGEN_BIN:-$(command -v xcodegen || true)}"
if [ -z "$XCODEGEN_BIN" ]; then
  echo "error: xcodegen not found (install via 'brew install xcodegen' or set XCODEGEN_BIN)" >&2
  exit 1
fi

export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-16.0}"

case "$MODE" in
  device)
    RUST_TARGET="aarch64-apple-ios"
    SDK="iphoneos"
    DESTINATION="generic/platform=iOS"
    CONFIG="Release"
    CARGO_FLAGS="--release"
    PROFILE_DIR="release"
    EXTRA_XCODE_FLAGS=(ARCHS=arm64)
    ;;
  sim)
    HOST_ARCH="$(uname -m)"
    if [ "$HOST_ARCH" = "arm64" ]; then
      RUST_TARGET="aarch64-apple-ios-sim"
      SIM_ARCH="arm64"
    else
      RUST_TARGET="x86_64-apple-ios"
      SIM_ARCH="x86_64"
    fi
    SDK="iphonesimulator"
    DESTINATION="generic/platform=iOS Simulator"
    CONFIG="Debug"
    CARGO_FLAGS="--release"
    PROFILE_DIR="release"
    EXTRA_XCODE_FLAGS=(ARCHS="$SIM_ARCH" ONLY_ACTIVE_ARCH=YES)
    ;;
  *)
    echo "usage: $0 [device|sim]" >&2
    exit 1
    ;;
esac

SDK_PATH="$(xcrun --sdk "$SDK" --show-sdk-path)"
TARGET_ENV="$(echo "$RUST_TARGET" | tr '-' '_')"

export SDKROOT="$SDK_PATH"
export CMAKE_OSX_SYSROOT="$SDK_PATH"
export "CC_${TARGET_ENV}=$(xcrun --sdk "$SDK" -f clang)"
export "CXX_${TARGET_ENV}=$(xcrun --sdk "$SDK" -f clang++)"
export "AR_${TARGET_ENV}=$(xcrun --sdk "$SDK" -f ar)"
export CARGO_INCREMENTAL=0

echo "==> Building libhomp_ffi.a for $RUST_TARGET ($SDK)..."
cd "$ROOT_DIR"
rustup target add "$RUST_TARGET" >/dev/null 2>&1 || true
cargo build --locked $CARGO_FLAGS -p homp_ffi --target "$RUST_TARGET"

mkdir -p "$FRAMEWORKS_DIR"
cp "$ROOT_DIR/target/$RUST_TARGET/$PROFILE_DIR/libhomp_ffi.a" "$FRAMEWORKS_DIR/libhomp_ffi.a"

echo "==> Generating Xcode project via XcodeGen..."
cd "$IOS_DIR"
"$XCODEGEN_BIN" generate

echo "==> Building HompCord ($CONFIG, $SDK)..."
DERIVED="$OUT_DIR/DerivedData-$MODE"
rm -rf "$DERIVED"
xcodebuild \
  -project "$IOS_DIR/HompCord.xcodeproj" \
  -scheme HompCord \
  -configuration "$CONFIG" \
  -sdk "$SDK" \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED" \
  "${EXTRA_XCODE_FLAGS[@]}" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_BUNDLE="$(find "$DERIVED/Build/Products" -maxdepth 2 -name "HompCord.app" | head -n 1)"
if [ -z "$APP_BUNDLE" ]; then
  echo "error: HompCord.app not found in $DERIVED/Build/Products" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
if [ "$MODE" = "device" ]; then
  rm -rf "$OUT_DIR/Payload" "$OUT_DIR/HompCord-iOS.ipa"
  mkdir -p "$OUT_DIR/Payload"
  cp -R "$APP_BUNDLE" "$OUT_DIR/Payload/HompCord.app"
  (cd "$OUT_DIR" && zip -qry "HompCord-iOS.ipa" Payload)
  rm -rf "$OUT_DIR/Payload"
  echo "==> Built unsigned IPA: $OUT_DIR/HompCord-iOS.ipa"
  shasum -a 256 "$OUT_DIR/HompCord-iOS.ipa"
else
  rm -rf "$OUT_DIR/HompCord-Simulator.app"
  cp -R "$APP_BUNDLE" "$OUT_DIR/HompCord-Simulator.app"
  echo "==> Built Simulator app: $OUT_DIR/HompCord-Simulator.app"
fi
