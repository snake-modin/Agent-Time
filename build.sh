#!/bin/bash
set -euo pipefail

project="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/ai-usage-timer.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT

app_name="AI 使用计时器.app"
bundle="$scratch/$app_name"
cache="${AI_TIMER_MODULE_CACHE:-$scratch/cache}"
output="${AI_TIMER_OUTPUT_DIR:-$project}"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$cache"

arch="$(uname -m)"
swiftc -swift-version 5 -target "$arch-apple-macos13.0" -module-cache-path "$cache" -O \
    "$project"/Sources/*.swift -o "$bundle/Contents/MacOS/AITimer"
cp "$project/Info.plist" "$bundle/Contents/Info.plist"

swiftc -module-cache-path "$cache" "$project/DrawIcon.swift" -o "$scratch/draw-icon"
"$scratch/draw-icon" "$bundle/Contents/Resources/TimerIcon.icns"
codesign --force --sign - --options runtime --entitlements "$project/Automation.entitlements" "$bundle"
codesign --verify --strict "$bundle"
mkdir -p "$output"
ditto "$bundle" "$output/$app_name"
printf '%s\n' "$output/$app_name"
