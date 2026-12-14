#!/bin/bash
# Installs this folder as an Omarchy shell plugin (mdespeuilles.expose),
# puts its icon on the bar, and optionally binds a shortcut. The shortcut can
# also be changed later from the settings (right click on the bar icon).
#
#   ./install.sh                    copy the plugin and put the icon on the bar
#   ./install.sh --bind "SUPER + E" also bind that shortcut in ~/.config/hypr/bindings.lua
#
# The shell watches ~/.config/omarchy/plugins without following symlinks, so
# the plugin is copied, not linked. Re-run after every change.

set -euo pipefail

id="mdespeuilles.expose"
source_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
target="$HOME/.config/omarchy/plugins/$id"
bind=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bind) bind="${2:?--bind needs a key, e.g. \"SUPER + E\"}"; shift 2 ;;
    *) echo "Usage: install.sh [--bind \"SUPER + E\"]" >&2; exit 1 ;;
  esac
done

mkdir -p "$target"
for f in manifest.json Expose.qml WindowCard.qml BarWidget.qml SettingsDialog.qml ExposeModel.js Shortcut.js shortcut.sh; do
  cp "$source_dir/$f" "$target/$f"
done
rm -rf "$target/i18n"
cp -r "$source_dir/i18n" "$target/i18n"
echo "Installed $id in $target"

omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
omarchy plugin enable "$id" >/dev/null 2>&1 || true

# Leaves the icon where it is if it is already on the bar.
omarchy bar put "$id" --section left >/dev/null 2>&1 || true

if [[ -n $bind ]]; then
  bash "$target/shortcut.sh" set "$bind"
  echo "Bound $bind to Exposé in ~/.config/hypr/bindings.lua"
fi
