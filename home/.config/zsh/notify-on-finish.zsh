# Desktop notification when a long-running command finishes.
# Emits OSC 777; WezTerm turns it into a desktop notification
# (suppressed for the focused pane via notification_handling).
# Sourced from ~/.zshrc.

: ${NOTIFY_MIN_SECONDS:=10}   # only notify for commands taking at least this long

zmodload zsh/datetime
autoload -Uz add-zsh-hook

_notify_preexec() {
  _notify_cmd_start=$EPOCHSECONDS
  _notify_cmd_name=$1
}

# True if you're looking at this exact pane: Hyprland's active window is
# WezTerm and WezTerm's focused pane is ours. (WezTerm can't tell on its own
# under Hyprland, so its notification_handling is AlwaysShow.)
_notify_pane_is_focused() {
  (( $+commands[hyprctl] && $+commands[jq] )) || return 1
  [[ $(hyprctl activewindow -j 2>/dev/null | jq -r .class) == org.wezfurlong.wezterm ]] || return 1
  [[ -n $WEZTERM_PANE ]] || return 0
  wezterm cli list-clients --format json 2>/dev/null \
    | jq -e --argjson p "$WEZTERM_PANE" 'any(.[]; .focused_pane_id == $p)' >/dev/null
}

_notify_precmd() {
  local st=${_notify_status:-0}
  [[ -n $_notify_cmd_start ]] || return
  local el=$(( EPOCHSECONDS - _notify_cmd_start ))
  unset _notify_cmd_start
  (( el >= NOTIFY_MIN_SECONDS )) || return
  [[ $TERM_PROGRAM == WezTerm ]] || return
  _notify_pane_is_focused && return
  local title
  (( st == 0 )) && title="✔ Done" || title="✘ Failed ($st)"
  # ';' separates OSC 777 fields, so strip it from the command text
  local body="${${_notify_cmd_name[1,80]}//;/,} (${el}s)"
  printf '\e]777;notify;%s;%s\a' "$title" "$body"
}

add-zsh-hook preexec _notify_preexec
add-zsh-hook precmd  _notify_precmd
# Capture the command's exit status before other precmd hooks (p10k etc.) clobber $?.
_notify_save_status() { _notify_status=$? }
precmd_functions=(_notify_save_status ${precmd_functions:#_notify_save_status})
