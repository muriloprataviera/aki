#!/bin/sh
# Installs (or updates) Aki on Linux in one line:
#   curl -fsSL https://aki-updates.vercel.app/linux | sh
# Downloads the newest Linux package, checks it, and puts the aki command in
# ~/.local/bin and Aki's GNOME extension in ~/.local/share (nothing outside the home folder).
# deploy-host.sh fills in which package and its SHA-256, from updates/linux.txt.
set -eu

HOST=https://aki-updates.vercel.app
ID=@ID@
SHA256=@SHA256@

say() { printf '\033[1;31m●\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31m✗\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = Linux ] || fail "This installs Aki on Linux. On a Mac: curl -fsSL $HOST/aki-install.sh | sh"
[ "$(uname -m)" = x86_64 ] || fail "Aki on Linux needs a 64-bit Intel or AMD computer (x86_64) for now."
command -v gnome-shell >/dev/null 2>&1 || fail "Aki on Linux needs GNOME (Ubuntu 25.04 or later)."
gnome=$(gnome-shell --version 2>/dev/null | sed -n 's/[^0-9]*\([0-9][0-9]*\).*/\1/p')
[ "${gnome:-0}" -ge 48 ] || fail "Aki needs GNOME 48 or later (this computer has $(gnome-shell --version 2>/dev/null)): Ubuntu 25.04 or later."
for c in curl tar sha256sum gsettings glib-compile-schemas python3; do
  command -v "$c" >/dev/null 2>&1 || fail "Aki's installer needs $c."
done
# The aki command carries Swift's libraries; from the system it needs libcurl (on Ubuntu's desktop already).
# (ldconfig may live outside a user's PATH, in /sbin; if it isn't found at all, don't guess.)
libs=$( (ldconfig -p || /sbin/ldconfig -p || /usr/sbin/ldconfig -p) 2>/dev/null || true)
if [ -n "$libs" ] && ! printf '%s' "$libs" | grep -q 'libcurl\.so\.4'; then
  fail "Aki needs libcurl first: sudo apt install libcurl4t64   (then run this again)"
fi
if [ "${XDG_SESSION_TYPE:-}" = x11 ]; then
  say "Note: this session is on X11. Aki is made for GNOME on Wayland (Ubuntu's default)."
fi

say "Aki $ID for Linux"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
name="Aki-$ID-linux-x86_64.tar.gz"
curl -fL --progress-bar "$HOST/linux/$ID/$name" -o "$tmp/$name" || fail "Download failed."
[ "$(sha256sum "$tmp/$name" | cut -d' ' -f1)" = "$SHA256" ] \
  || fail "The download isn't intact (its SHA-256 doesn't match). Nothing was installed."
tar -xzf "$tmp/$name" -C "$tmp" || fail "Couldn't unpack the download."
bash "$tmp/aki/install.sh" "$tmp/aki"
