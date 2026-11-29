#!/usr/bin/env bash
# Fills the booted iOS Simulator's photo library with stock photos (Lorem Picsum) for testing.
# Usage: scripts/seed-simulator-photos.sh [count] [device]
#   count  — how many photos to add (default 40)
#   device — simulator UDID or "booted" (default booted)
set -euo pipefail

COUNT="${1:-40}"
DEVICE="${2:-booted}"
DIR="$(mktemp -d)"
trap 'rm -rf "$DIR"' EXIT

echo "Downloading $COUNT photos..."
for i in $(seq 1 "$COUNT"); do
  # A random seed means a new set on every run; use different sizes for variety.
  w=$(( (RANDOM % 2) ? 1200 : 1600 )); h=$(( w == 1200 ? 1600 : 1200 ))
  curl -sSfL -o "$DIR/photo_$i.jpg" "https://picsum.photos/seed/$RANDOM$i/$w/$h" &
done
wait

xcrun simctl addmedia "$DEVICE" "$DIR"/*.jpg
echo "Added $(ls "$DIR" | wc -l | tr -d ' ') photos to simulator ($DEVICE)."
