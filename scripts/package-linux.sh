#!/bin/bash
# Builds the Linux package people install without Swift: the aki command, with Swift's
# own libraries inside it, plus the GNOME extension and linux/install.sh. Built from the
# committed code (HEAD) on Ubuntu 24.04, whose system library is older than any GNOME
# Aki runs on (48+, Ubuntu 25.04+), so the command runs there and on anything newer.
#   scripts/package-linux.sh   → dist/linux/<id>/Aki-<id>-linux-x86_64.tar.gz
# <id> is the app version and the commit (0.14.3-beta.1-94b9cbe). Nothing leaves this
# computer: scripts/publish-linux.sh puts it online.
set -euo pipefail
cd "$(dirname "$0")/.."
# The version and the code both from HEAD, so the name never claims what isn't inside.
version=$(git show HEAD:Sources/AkiCore/AkiHome.swift | sed -n 's/.*static let version = "\(.*\)".*/\1/p')
id="$version-$(git rev-parse --short=7 HEAD)"
out=dist/linux/$id
name=Aki-$id-linux-x86_64.tar.gz
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

git archive HEAD | tar -x -C "$work"
mkdir -p "$out"
# Build, pack and checksum all inside the container (GNU tar and sha256sum there, on any host).
docker run --rm --platform linux/amd64 -v "$work:/w" -v "$PWD/$out:/out" -w /w swift:6.1-noble bash -c "
  set -e
  swift build -c release --product aki --static-swift-stdlib --scratch-path /tmp/build >&2
  mkdir -p /tmp/pkg/aki
  cp \"\$(swift build -c release --product aki --static-swift-stdlib --scratch-path /tmp/build --show-bin-path)/aki\" /tmp/pkg/aki/aki
  cp -r linux/gnome-extension/aki@useaki.ai linux/install.sh /tmp/pkg/aki/
  echo '$id' > /tmp/pkg/aki/VERSION
  tar -C /tmp/pkg --owner=0 --group=0 -czf '/out/$name' aki
  cd /out && sha256sum '$name' > '$name.sha256'
  chown $(id -u):$(id -g) '/out/$name' '/out/$name.sha256'"
echo "$out/$name"
