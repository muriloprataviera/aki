#!/bin/bash
# Puts Aki in place on Linux (GNOME) from a folder that holds the aki command and the
# aki@useaki.ai extension: the downloaded package (this script travels inside it) or a
# fresh build (scripts/install-linux.sh). Nothing outside the home folder changes.
#   linux/install.sh [folder]   (default: the folder this script is in)
set -euo pipefail
src=${1:-$(dirname "$0")}
uuid=aki@useaki.ai
[ -x "$src/aki" ] && [ -f "$src/$uuid/metadata.json" ] || { echo "aki or the extension is missing in $src" >&2; exit 1; }

install -Dm755 "$src/aki" "$HOME/.local/bin/aki"

ext="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$uuid"
rm -rf "$ext"
mkdir -p "$ext"
cp -r "$src/$uuid/." "$ext/"
glib-compile-schemas "$ext/schemas"

# On at the next login (GNOME keeps the lists; nothing else in them changes). Installing again
# turns Aki back on even if it was turned off in Extensions: the off list wins over the on list.
disabled=$(gsettings get org.gnome.shell disabled-extensions)
if [[ "$disabled" == *"'$uuid'"* ]]; then
    gsettings set org.gnome.shell disabled-extensions "$(python3 -c 'import ast,sys; l=ast.literal_eval(sys.argv[1].replace("@as ","")); print([x for x in l if x!=sys.argv[2]])' "$disabled" "$uuid")"
fi
enabled=$(gsettings get org.gnome.shell enabled-extensions)
if [[ "$enabled" != *"'$uuid'"* ]]; then
    gsettings set org.gnome.shell enabled-extensions "$(python3 -c 'import ast,sys; l=ast.literal_eval(sys.argv[1].replace("@as ","")); l.append(sys.argv[2]); print(l)' "$enabled" "$uuid")"
fi

echo "aki: $HOME/.local/bin/aki ($("$HOME/.local/bin/aki" --version))"
echo "GNOME extension: $ext"
# GNOME on Wayland reads an extension's files once per login: a new one, or new files
# for one already running, take effect after logging out and back in.
if gnome-extensions info "$uuid" >/dev/null 2>&1; then
    gnome-extensions enable "$uuid" 2>/dev/null || true
fi
echo "Log out and back in once so GNOME loads it; then press Shift+Super+A."
