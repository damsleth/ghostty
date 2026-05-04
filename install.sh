#!/usr/bin/env bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────
# Ghostty add-ons installer
#
# Manages opt-in features in the user's Ghostty config:
#   - theme-picker      : fzf TUI w/ live preview (Cmd+Shift+T)
#   - hotkey-show-hide  : Alt+Space toggles ghostty visibility
#   - hotkey-transparency: Cmd+U toggles background opacity
#
# Each feature lives between sentinel comment markers in the
# ghostty config so it's independently install/uninstall-able
# and safe to remove by hand. On install, any pre-existing
# unmanaged line matching the feature is absorbed (replaced).
# ─────────────────────────────────────────────────────────────

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$HOME/.config/ghostty/ghostty-set-theme"
GHOSTTY_CONFIG="$HOME/Library/Application Support/com.mitchellh.ghostty/config"
THEME_PICKER_SCRIPTS=(ghostty-pick-theme ghostty-set-theme)

# ── Theme tokens ───────────────────────────────────────────

BOLD='\033[1m'
DIM='\033[2m'
GREEN='\033[32m'
RED='\033[31m'
CYAN='\033[36m'
RESET='\033[0m'
CHECK='◉'
EMPTY='◯'
ARROW='▸'

# ── Feature registry (parallel arrays, bash 3 friendly) ────

FEATURES=(theme-picker hotkey-show-hide hotkey-transparency)
TITLES=(
  "Theme Picker"
  "Global Show/Hide Hotkey"
  "Transparency Toggle"
)
DESCS=(
  "fzf TUI w/ live preview - Cmd+Shift+T or via command palette"
  "Alt+Space toggles ghostty visibility (like iTerm hotkey)"
  "Cmd+U toggles background opacity (like iTerm cmd+u)"
)

mark_begin() { printf '# >>> ghostty-installer:%s (managed: do not edit between markers) >>>' "$1"; }
mark_end()   { printf '# <<< ghostty-installer:%s <<<' "$1"; }

# Body of each managed block. Returns the lines to inject between markers.
feature_body() {
  case "$1" in
    theme-picker)
      printf '%s\n' "# Theme picker (fzf TUI w/ live preview, swaps active light/dark slot, auto-reloads)"
      printf '%s\n' "keybind = super+shift+t=text:$INSTALL_DIR/ghostty-pick-theme\\x0d"
      printf '%s\n' "command-palette-entry = title:\"Pick Theme...\",description:\"Switch theme via fzf picker (active slot only).\",action:text:$INSTALL_DIR/ghostty-pick-theme\\x0d"
      ;;
    hotkey-show-hide)
      printf '%s\n' "# Show/hide Ghostty globally (like iTerm hotkey, no quake dropdown)"
      printf '%s\n' "keybind = global:alt+space=toggle_visibility"
      ;;
    hotkey-transparency)
      printf '%s\n' "# Transparency toggle (like iTerm's cmd+u)"
      printf '%s\n' "keybind = super+u=toggle_background_opacity"
      ;;
  esac
}

# ERE that matches *unmanaged* lines this feature owns.
# Used to absorb pre-existing manual config on install (avoids dupes).
feature_unmanaged_re() {
  case "$1" in
    theme-picker)        printf '%s' '^[[:space:]]*(keybind|command-palette-entry)[[:space:]]*=.*ghostty-pick-theme' ;;
    hotkey-show-hide)    printf '%s' '^[[:space:]]*keybind[[:space:]]*=[[:space:]]*global:alt[+]space=toggle_visibility' ;;
    hotkey-transparency) printf '%s' '^[[:space:]]*keybind[[:space:]]*=[[:space:]]*super[+]u=toggle_background_opacity' ;;
  esac
}

# ── State detection ────────────────────────────────────────

config_has_block() {
  [ -f "$GHOSTTY_CONFIG" ] || return 1
  grep -qF "$(mark_begin "$1")" "$GHOSTTY_CONFIG"
}

scripts_installed() {
  for s in "${THEME_PICKER_SCRIPTS[@]}"; do
    [ -f "$INSTALL_DIR/$s" ] || return 1
  done
  return 0
}

feature_installed() {
  case "$1" in
    theme-picker) scripts_installed && config_has_block "$1" ;;
    *)            config_has_block "$1" ;;
  esac
}

# ── Config mutation ────────────────────────────────────────

# Strip the managed block for $1 from the config (idempotent).
strip_block() {
  local id="$1"
  [ -f "$GHOSTTY_CONFIG" ] || return 0
  config_has_block "$id" || return 0
  awk -v b="$(mark_begin "$id")" -v e="$(mark_end "$id")" '
    BEGIN { in_block = 0 }
    {
      if (in_block) { if ($0 == e) in_block = 0; next }
      if ($0 == b) {
        # drop the leading blank-line separator we wrote on append
        if (buf_set && buf == "") buf_set = 0
        in_block = 1; next
      }
      if (buf_set) print buf
      buf = $0; buf_set = 1
    }
    END { if (buf_set) print buf }
  ' "$GHOSTTY_CONFIG" > "$GHOSTTY_CONFIG.tmp"
  mv "$GHOSTTY_CONFIG.tmp" "$GHOSTTY_CONFIG"
}

# Strip lines outside any managed block matching $regex.
# Comments above such lines are left alone (we'd need semantic awareness).
strip_unmanaged() {
  local regex="$1"
  [ -f "$GHOSTTY_CONFIG" ] || return 0
  awk -v re="$regex" '
    /^# >>> ghostty-installer:.* >>>/ { in_managed = 1 }
    /^# <<< ghostty-installer:.* <<</ { print; in_managed = 0; next }
    {
      if (!in_managed && $0 ~ re) next
      print
    }
  ' "$GHOSTTY_CONFIG" > "$GHOSTTY_CONFIG.tmp"
  mv "$GHOSTTY_CONFIG.tmp" "$GHOSTTY_CONFIG"
}

# Strip any legacy "ghostty-set-theme" managed block from a previous installer
# version (predated the per-feature ghostty-installer: marker scheme).
strip_legacy_blocks() {
  [ -f "$GHOSTTY_CONFIG" ] || return 0
  grep -qF '# >>> ghostty-set-theme (managed:' "$GHOSTTY_CONFIG" || return 0
  awk '
    BEGIN { in_block = 0 }
    /^# >>> ghostty-set-theme \(managed:/ {
      if (buf_set && buf == "") buf_set = 0
      in_block = 1; next
    }
    /^# <<< ghostty-set-theme <<</ {
      if (in_block) { in_block = 0; next }
    }
    {
      if (in_block) next
      if (buf_set) print buf
      buf = $0; buf_set = 1
    }
    END { if (buf_set) print buf }
  ' "$GHOSTTY_CONFIG" > "$GHOSTTY_CONFIG.tmp"
  mv "$GHOSTTY_CONFIG.tmp" "$GHOSTTY_CONFIG"
}

# Append a managed block to the config.
append_block() {
  local id="$1"
  {
    printf '\n%s\n' "$(mark_begin "$id")"
    feature_body "$id"
    printf '%s\n' "$(mark_end "$id")"
  } >> "$GHOSTTY_CONFIG"
}

# ── Per-feature install/uninstall ──────────────────────────

install_feature() {
  local id="$1" re
  case "$id" in
    theme-picker)
      mkdir -p "$INSTALL_DIR"
      for s in "${THEME_PICKER_SCRIPTS[@]}"; do
        cp "$SCRIPT_DIR/$s" "$INSTALL_DIR/$s"
        chmod +x "$INSTALL_DIR/$s"
      done
      ;;
  esac
  # Make sure the ghostty config exists - create an empty one if the user
  # has never launched ghostty / wiped their config dir. mkdir -p handles
  # the case where the parent dir is also missing.
  if [ ! -f "$GHOSTTY_CONFIG" ]; then
    mkdir -p "$(dirname "$GHOSTTY_CONFIG")"
    : > "$GHOSTTY_CONFIG"
  fi
  strip_legacy_blocks
  re="$(feature_unmanaged_re "$id")"
  strip_block "$id"
  [ -n "$re" ] && strip_unmanaged "$re"
  append_block "$id"
}

uninstall_feature() {
  local id="$1"
  case "$id" in
    theme-picker)
      [ -d "$INSTALL_DIR" ] && rm -rf "$INSTALL_DIR"
      ;;
  esac
  strip_block "$id"
}

# ── Interactive checkbox UI ────────────────────────────────

interactive_menu() {
  local count=${#FEATURES[@]}
  local cursor=0
  local i selected=() actual=()

  for i in $(seq 0 $((count - 1))); do
    if feature_installed "${FEATURES[$i]}"; then
      selected+=("1"); actual+=("1")
    else
      selected+=("0"); actual+=("0")
    fi
  done

  tput civis 2>/dev/null || true
  trap 'tput cnorm 2>/dev/null || true' EXIT

  while true; do
    printf '\033[H\033[2J'
    echo -e "${BOLD}Ghostty Add-ons${RESET}  ${DIM}($SCRIPT_DIR)${RESET}"
    echo -e "${DIM}↑/↓ navigate  ·  space toggle  ·  enter apply  ·  q quit${RESET}"
    echo ""

    for i in $(seq 0 $((count - 1))); do
      local prefix checkbox indicator=""
      if [ "$i" -eq "$cursor" ]; then prefix="${CYAN}${ARROW}${RESET} "; else prefix="  "; fi
      if [ "${selected[$i]}" = "1" ]; then checkbox="${GREEN}${CHECK}${RESET}"; else checkbox="${DIM}${EMPTY}${RESET}"; fi

      if [ "${selected[$i]}" = "1" ] && [ "${actual[$i]}" = "0" ]; then
        indicator=" ${GREEN}← install${RESET}"
      elif [ "${selected[$i]}" = "0" ] && [ "${actual[$i]}" = "1" ]; then
        indicator=" ${RED}← uninstall${RESET}"
      fi

      echo -e "${prefix}${checkbox}  ${BOLD}${TITLES[$i]}${RESET}${indicator}"
      echo -e "      ${DIM}${DESCS[$i]}${RESET}"
    done

    local installs=0 uninstalls=0
    for i in $(seq 0 $((count - 1))); do
      [ "${selected[$i]}" = "1" ] && [ "${actual[$i]}" = "0" ] && installs=$((installs + 1))
      [ "${selected[$i]}" = "0" ] && [ "${actual[$i]}" = "1" ] && uninstalls=$((uninstalls + 1))
    done

    echo ""
    if [ $installs -gt 0 ] || [ $uninstalls -gt 0 ]; then
      local parts=()
      [ $installs -gt 0 ]   && parts+=("${GREEN}${installs} to install${RESET}")
      [ $uninstalls -gt 0 ] && parts+=("${RED}${uninstalls} to uninstall${RESET}")
      local summary="" sep=""
      for p in "${parts[@]}"; do summary="${summary}${sep}${p}"; sep=", "; done
      echo -e "  ${summary}  ${DIM}— press enter to apply${RESET}"
    else
      echo -e "  ${DIM}No changes${RESET}"
    fi

    IFS= read -rsn1 key
    case "$key" in
      A|k) [ $cursor -gt 0 ] && cursor=$((cursor - 1)) ;;
      B|j) [ $cursor -lt $((count - 1)) ] && cursor=$((cursor + 1)) ;;
      ' ')
        if [ "${selected[cursor]}" = "1" ]; then selected[cursor]="0"; else selected[cursor]="1"; fi
        ;;
      '') apply_changes "${selected[@]}"; return ;;
      q|Q) echo ""; echo "No changes made."; return ;;
      $'\x1b')
        read -rsn2 rest
        case "$rest" in
          '[A') [ $cursor -gt 0 ] && cursor=$((cursor - 1)) ;;
          '[B') [ $cursor -lt $((count - 1)) ] && cursor=$((cursor + 1)) ;;
        esac
        ;;
    esac
  done
}

apply_changes() {
  local desired=("$@")
  local count=${#FEATURES[@]} i changed=0

  echo ""
  for i in $(seq 0 $((count - 1))); do
    local id="${FEATURES[$i]}" was now
    feature_installed "$id" && was=1 || was=0
    now="${desired[$i]}"
    if [ "$now" = "1" ] && [ "$was" = "0" ]; then
      install_feature "$id"
      echo -e "  ${GREEN}${CHECK}${RESET} installed ${BOLD}${TITLES[$i]}${RESET}"
      changed=$((changed + 1))
    elif [ "$now" = "0" ] && [ "$was" = "1" ]; then
      uninstall_feature "$id"
      echo -e "  ${RED}${CROSS}${RESET} uninstalled ${BOLD}${TITLES[$i]}${RESET}"
      changed=$((changed + 1))
    fi
  done

  if [ $changed -eq 0 ]; then
    echo "No changes made."
  else
    echo ""
    echo -e "${DIM}Reload ghostty (${RESET}${CYAN}Cmd+Shift+,${RESET}${DIM}) to apply.${RESET}"
  fi
}

# ── CLI ────────────────────────────────────────────────────

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

  (no args)              Interactive checkbox UI
  --install <feature>    Install a feature
  --uninstall <feature>  Uninstall a feature
  --install-all          Install every feature
  --uninstall-all        Uninstall every feature
  --list                 Show all features and their install state
  --help                 Show this help

Features:
$(for i in "${!FEATURES[@]}"; do printf '  %-22s %s\n' "${FEATURES[$i]}" "${DESCS[$i]}"; done)
EOF
}

cmd_list() {
  for i in "${!FEATURES[@]}"; do
    local id="${FEATURES[$i]}"
    if feature_installed "$id"; then
      printf "  ${GREEN}${CHECK}${RESET} %-22s ${DIM}%s${RESET}\n" "$id" "${TITLES[$i]}"
    else
      printf "  ${DIM}${EMPTY} %-22s %s${RESET}\n" "$id" "${TITLES[$i]}"
    fi
  done
}

cmd_install() {
  local want="$1"
  for id in "${FEATURES[@]}"; do
    if [ "$id" = "$want" ]; then install_feature "$id"; echo "installed: $id"; return; fi
  done
  echo "unknown feature: $want" >&2; exit 1
}

cmd_uninstall() {
  local want="$1"
  for id in "${FEATURES[@]}"; do
    if [ "$id" = "$want" ]; then uninstall_feature "$id"; echo "uninstalled: $id"; return; fi
  done
  echo "unknown feature: $want" >&2; exit 1
}

case "${1:-}" in
  --install)       cmd_install "${2:?feature name required}" ;;
  --uninstall)     cmd_uninstall "${2:?feature name required}" ;;
  --install-all)   for id in "${FEATURES[@]}"; do install_feature "$id"; done; echo "all features installed" ;;
  --uninstall-all) for id in "${FEATURES[@]}"; do uninstall_feature "$id"; done; echo "all features uninstalled" ;;
  --list)          cmd_list ;;
  --help|-h)       usage ;;
  "")              interactive_menu ;;
  *)               echo "unknown option: $1" >&2; usage; exit 1 ;;
esac
