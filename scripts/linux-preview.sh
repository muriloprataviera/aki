#!/bin/bash
# Aki's GNOME extension in a GNOME of its own, in a window (Mutter's devkit): see it
# without logging out. Its settings and extensions are kept apart from your session's;
# marks are real (your ~/.aki, your Orca tabs). Needs mutter-dev-bin.
# Inside, marking opens with Shift+Super+A, or: scripts/linux-preview.sh mark
set -euo pipefail
cd "$(dirname "$0")/.."
root="${TMPDIR:-/tmp}/aki-preview-$USER"

if [[ "${1:-}" == "mark" ]]; then
    DBUS_SESSION_BUS_ADDRESS=$(cat "$root/bus") gdbus call --session -d ai.useaki.Aki.Test \
        -o /ai/useaki/Aki/Test -m ai.useaki.Aki.Test.Open >/dev/null
    exit
fi

swift build --product aki
bin=$(swift build --show-bin-path)/aki
mkdir -p "$root/data/gnome-shell/extensions" "$root/config" "$root/cache"
ln -sfn "$PWD/linux/gnome-extension/aki@useaki.ai" "$root/data/gnome-shell/extensions/aki@useaki.ai"
glib-compile-schemas linux/gnome-extension/aki@useaki.ai/schemas

# The variables go to the bus itself, so its settings service writes only in $root.
exec env XDG_CONFIG_HOME="$root/config" XDG_DATA_HOME="$root/data" XDG_CACHE_HOME="$root/cache" \
    AKI_BIN="$bin" AKI_SHELL_TEST=1 dbus-run-session -- bash -c '
        echo "$DBUS_SESSION_BUS_ADDRESS" > "'"$root"'/bus"
        gsettings set org.gnome.shell disable-user-extensions false
        gsettings set org.gnome.shell enabled-extensions "[\"aki@useaki.ai\"]"
        gsettings set org.gnome.shell welcome-dialog-last-shown-version "999"
        gnome-shell --devkit --wayland --wayland-display aki-preview-0'
