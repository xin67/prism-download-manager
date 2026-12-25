#!/usr/bin/env bash
set -euo pipefail

MACOS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$MACOS_ROOT/.." && pwd)"

export MACOSX_DEPLOYMENT_TARGET="26.0"

echo "==> [Gate 1/4] Rust FFI Bridge Unit Tests (prism-ffi)..."
cd "$REPO_ROOT"
cargo test -p prism-ffi

if [[ ! -f "$REPO_ROOT/target/release/libprism_ffi.a" ]]; then
  echo "==> Building target/release/libprism_ffi.a required for Swift linkage..."
  cargo build --release -p prism-ffi
fi

echo "==> [Gate 2/4] Swift 6.2 Model & Contract Unit Tests (PrismWireTests)..."
swift test --package-path "$MACOS_ROOT" \
  --disable-sandbox \
  --cache-path /tmp/spm-prism-cache \
  --config-path /tmp/spm-prism-cfg \
  --security-path /tmp/spm-prism-sec

echo "==> [Gate 3/4] Swift 6.2 Strict Concurrency Build (macOS 26.0+)..."
swift build --package-path "$MACOS_ROOT" \
  --disable-sandbox \
  --cache-path /tmp/spm-prism-cache \
  --config-path /tmp/spm-prism-cfg \
  --security-path /tmp/spm-prism-sec

echo "==> [Gate 4/4] Static Architecture & macOS 26+ Liquid Glass Redline Audit..."
if grep -rn "import UIKit" "$MACOS_ROOT/Sources" "$MACOS_ROOT/App"; then
  echo "FAIL: Forbidden UIKit import found!" >&2
  exit 1
fi
if grep -rn "#available(macOS" "$MACOS_ROOT/Sources" "$MACOS_ROOT/App"; then
  echo "FAIL: Legacy #available(macOS ...) fallback branch found!" >&2
  exit 1
fi
if grep -rn -E "import (SwiftUI|AppKit)" "$MACOS_ROOT/Sources/PrismWire"; then
  echo "FAIL: PrismWire must remain pure Foundation!" >&2
  exit 1
fi
if grep -rn -E "\.(ultraThinMaterial|regularMaterial|thinMaterial)" "$MACOS_ROOT/Sources" "$MACOS_ROOT/App"; then
  echo "FAIL: Fake legacy material found instead of macOS 26 Liquid Glass!" >&2
  exit 1
fi
if cargo tree -p prism-ffi | grep -q "prism-send"; then
  echo "FAIL: prism-send dependency must not exist in prism-ffi dependency graph!" >&2
  exit 1
fi
if ! diff -u "$REPO_ROOT/crates/prism-ffi/include/prism_ffi.h" "$MACOS_ROOT/Sources/CPrismFFI/include/prism_ffi.h"; then
  echo "FAIL: C FFI headers diverged between crates/prism-ffi and macos/Sources/CPrismFFI!" >&2
  exit 1
fi

echo "==> All 4 verification gates passed!"
