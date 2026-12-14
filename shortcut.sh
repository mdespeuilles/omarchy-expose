#!/bin/bash
# Reads and writes the Exposé shortcut in ~/.config/hypr/bindings.lua, which
# Hyprland reloads by itself when the file changes.
#
#   shortcut.sh get                  prints "<combo><TAB><label>", or nothing
#   shortcut.sh set <combo> [label]  replaces (or adds) the binding
#   shortcut.sh clear                removes it
#
# The combo is validated against a strict pattern and the label is stripped of
# control characters, so neither can break out of the Lua line it lands in.

set -euo pipefail

id="mdespeuilles.expose"
file="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/bindings.lua"
marker="-- Exposé (Mission Control)"
combo_re='^((SUPER|CTRL|ALT|SHIFT) \+ ){0,4}(code:[0-9]{1,3}|[A-Za-z][A-Za-z0-9_]{0,23})$'

# The file without the Exposé block, trailing blank lines dropped.
without_block() {
  [[ -f $file ]] || return 0
  grep -v -F -e "$marker" -e "panel = \"$id\"" "$file" \
    | awk '{ lines[NR] = $0 } END { n = NR; while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--; for (i = 1; i <= n; i++) print lines[i] }'
}

write_file() {
  local tmp
  tmp="$(mktemp)"
  cat > "$tmp"
  mkdir -p "$(dirname -- "$file")"
  [[ -f $file ]] && cp -- "$file" "$file.bak.expose"
  # Write through, so a symlinked bindings.lua stays a symlink.
  cat -- "$tmp" > "$file"
  rm -f -- "$tmp"
}

case "${1:-}" in
  get)
    [[ -f $file ]] || exit 0
    line="$(grep -F "panel = \"$id\"" "$file" | grep -v -E '^[[:space:]]*--' | head -n 1 || true)"
    combo="$(sed -nE 's/^[[:space:]]*o\.(re)?bind\("([^"]+)".*/\2/p' <<<"$line")"
    [[ -n $combo ]] || exit 0
    label="$(grep -F -e "$marker ·" "$file" | head -n 1 | sed -E 's/^.*· //' || true)"
    printf '%s\t%s\n' "$combo" "$label"
    ;;
  set)
    combo="${2:-}"
    label="${3:-$combo}"
    if [[ ! $combo =~ $combo_re ]]; then
      echo "invalid shortcut: $combo" >&2
      exit 2
    fi
    label="$(printf '%s' "$label" | tr -d '[:cntrl:]' | cut -c1-60)"
    {
      without_block
      printf '\n%s · %s\no.bind("%s", "Exposé", { panel = "%s" })\n' "$marker" "$label" "$combo" "$id"
    } | write_file
    ;;
  clear)
    without_block | write_file
    ;;
  *)
    echo "Usage: shortcut.sh get | set <combo> [label] | clear" >&2
    exit 1
    ;;
esac
