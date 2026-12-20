#!/usr/bin/env bash
# Run from my-nix on Apple silicon after importing both Apple bundles.
set -euo pipefail
if [[ $# == 0 ]]; then
  for mode in scoped full; do
    nix develop --impure --file tests/xcode.nix "$mode" --command bash "$0" "$mode"
  done
  exit
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
export CLANG_MODULE_CACHE_PATH="$work/modules"
case "$1" in
  scoped)
    [[ $SDKROOT == /nix/store/*-apple-sdk-*/* ]]
    [[ -z ${XCODE_TEST-} ]]
    ;;
  full)
    [[ $SDKROOT == /nix/store/*-Xcode.app/* ]]
    [[ $XCODE_TEST == "test value" ]]
    [[ "$(command -v clang++)" == "$CXX" ]]
    ;;
esac
[[ $(with-xcode printenv XCODE_TEST) == "test value" ]]
[[ $(xcrun --find metal) == /nix/store/*-Metal.xctoolchain/* ]]
[[ $(xcrun -sdk macosx -f metallib) == /nix/store/*-Metal.xctoolchain/* ]]
[[ $(xcrun -f clang) == /nix/store/*-Xcode.app/* ]]
with-xcode xcodebuild -version | grep -Fx 'Xcode 26.1'
printf '%s\n' '#include <metal_stdlib>' 'using namespace metal;' \
  'kernel void bump(device uint *a [[buffer(0)]], uint i [[thread_position_in_grid]]) { a[i] += 1; }' > smoke.metal
xcrun -sdk macosx metal -c smoke.metal -o smoke.air
xcrun --sdk macosx metallib smoke.air -o smoke.metallib
[[ $(head -c4 smoke.metallib) == MTLB ]]
printf '%s\n' '#include <stdint.h>' 'int main() { int32_t result = 0; return result; }' > smoke.cpp
clang++ smoke.cpp -o check
./check
with-xcode clang++ smoke.cpp -o apple
./apple
echo "$1 passed"
