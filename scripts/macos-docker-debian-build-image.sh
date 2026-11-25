#!/usr/bin/env bash
# Build ps4-android-tv-pro/debian-bookworm-slim:quiet (apt-utils baked in).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMG="${ATV_DOCKER_DEBIAN_IMAGE:-ps4-android-tv-pro/debian-bookworm-slim:quiet}"
docker build --platform linux/amd64 -t "$IMG" -f "$ROOT/docker/debian-bookworm-slim/Dockerfile" "$ROOT/docker/debian-bookworm-slim"
echo "Ready: $IMG"