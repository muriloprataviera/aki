#!/bin/bash
# Aki on Linux (GNOME): builds the aki command into ~/.local/bin and puts Aki's GNOME
# extension in ~/.local/share/gnome-shell/extensions. GNOME on Wayland loads a new
# extension at the next login; after that, ⇧Super+A marks.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product aki
bin=$(swift build -c release --show-bin-path)
install -Dm755 "$bin/aki" "$HOME/.local/bin/aki"

uuid=aki@useaki.ai
ext="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/$uuid"
rm -rf "$ext"
mkdir -p "$ext"
cp -r "linux/gnome-extension/$uuid/." "$ext/"
glib-compile-schemas "$ext/schemas"

# On at the next login (GNOME keeps the list; nothing else in it changes).
enabled=$(gsettings get org.gnome.shell enabled-extensions)
if [[ "$enabled" != *"'$uuid'"* ]]; then
    gsettings set org.gnome.shell enabled-extensions "$(python3 -c 'import ast,sys; l=ast.literal_eval(sys.argv[1].replace("@as ","")); l.append(sys.argv[2]); print(l)' "$enabled" "$uuid")"
fi

echo "aki: $HOME/.local/bin/aki ($("$HOME/.local/bin/aki" --version))"
echo "GNOME extension: $ext"
gnome-extensions info "$uuid" >/dev/null 2>&1 && gnome-extensions enable "$uuid" \
    || echo "Log out and back in once so GNOME loads it; then press Shift+Super+A."
