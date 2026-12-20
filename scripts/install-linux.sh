#!/bin/bash
# Aki on Linux (GNOME), from this source: builds the aki command and puts it in
# ~/.local/bin with Aki's GNOME extension (linux/install.sh). People without Swift use the
# ready package instead: curl -fsSL https://aki-updates.vercel.app/linux | sh
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product aki
bin=$(swift build -c release --show-bin-path)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp "$bin/aki" "$stage/aki"
cp -r linux/gnome-extension/aki@useaki.ai "$stage/"
linux/install.sh "$stage"
