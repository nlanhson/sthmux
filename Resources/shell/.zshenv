unset ZDOTDIR
[[ -r "$HOME/.zshenv" ]] && source "$HOME/.zshenv"
if [[ -o interactive ]]; then
  typeset -g +x STHMUX_RESUME
  _sthmux_prompt() {
    [[ -n "$STHMUX_BIN" && "$path[1]" != "$STHMUX_BIN" ]] && path=("$STHMUX_BIN" ${path:#$STHMUX_BIN})
    [[ -n "$STHMUX_REPLAY" && -r "$STHMUX_REPLAY" ]] && command cat -- "$STHMUX_REPLAY"
    unset STHMUX_REPLAY
  }
  typeset -ga precmd_functions
  precmd_functions+=(_sthmux_prompt)
fi
