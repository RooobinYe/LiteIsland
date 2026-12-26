#!/usr/bin/env bash
# Looks up in parallel what SwiftPM would look up one by one (run by GitHub Actions).
#
# On a new machine, each lookup starts all of xcodebuild. Afterwards, xcrun knows the answers.
set -uo pipefail

for sdk in macosx iphoneos appletvos watchos xros; do
  (xcrun --sdk "$sdk" --show-sdk-path && xcrun --sdk "$sdk" --show-sdk-platform-path) &
done
# Within `swift`, which sets SDKROOT, the same lookups count as different ones.
SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export SDKROOT
xcrun --show-sdk-platform-path &
for tool in swift clang vtool xctest metal; do
  xcrun --find "$tool" &
done
wait
