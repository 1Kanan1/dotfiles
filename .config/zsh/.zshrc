# Main interactive Zsh config

# Ensure PATH and OrbStack are set even in non-login interactive shells
if [[ ! -o login ]]; then
  [[ -r "$ZDOTDIR/conf.d/paths.zsh" ]] && source "$ZDOTDIR/conf.d/paths.zsh"
  [[ -r "$HOME/.orbstack/shell/init.zsh" ]] && source "$HOME/.orbstack/shell/init.zsh"
fi

# Options
unsetopt BEEP
setopt AUTO_CD
setopt INTERACTIVE_COMMENTS

# History (Atuin handles persistent history when installed; fall back to XDG file otherwise)
mkdir -p "$XDG_STATE_HOME/history" "$XDG_CACHE_HOME/zsh"
if (( $+commands[atuin] )); then
  unset HISTFILE
  HISTSIZE=1000
  SAVEHIST=0
else
  mkdir -p "$XDG_STATE_HOME/zsh"
  HISTFILE="$XDG_STATE_HOME/zsh/history"
  HISTSIZE=50000
  SAVEHIST=50000
  setopt EXTENDED_HISTORY
  setopt HIST_EXPIRE_DUPS_FIRST
  setopt HIST_IGNORE_DUPS
  setopt HIST_IGNORE_SPACE
  setopt HIST_REDUCE_BLANKS
  setopt SHARE_HISTORY
fi

# Key bindings (force emacs mode even though EDITOR=nvim)
bindkey -e
[[ -n "${key[Delete]:-}" ]] && bindkey "${key[Delete]}" delete-char
[[ -n "${key[Home]:-}" ]] && bindkey "${key[Home]}" beginning-of-line
[[ -n "${key[End]:-}" ]] && bindkey "${key[End]}" end-of-line
bindkey '^[[3~' delete-char
bindkey '^[[H' beginning-of-line
bindkey '^[[F' end-of-line
bindkey '^[[1;3D' backward-word
bindkey '^[[1;3C' forward-word

# Homebrew prefix lookup for completions and plugins
_brew_prefix="${HOMEBREW_PREFIX:-}"
if [[ -z "$_brew_prefix" ]]; then
  if [[ -d /opt/homebrew ]]; then
    _brew_prefix=/opt/homebrew
  elif [[ -d /usr/local/Homebrew ]]; then
    _brew_prefix=/usr/local
  elif [[ -d /home/linuxbrew/.linuxbrew ]]; then
    _brew_prefix=/home/linuxbrew/.linuxbrew
  fi
fi

# Functions and completions
typeset -U fpath FPATH
_zsh_extra_fpath=(
  "$ZDOTDIR/functions"
  "$ZDOTDIR/completions"
  ${_brew_prefix:+"$_brew_prefix/share/zsh-completions"}
  ${_brew_prefix:+"$_brew_prefix/share/zsh/site-functions"}
)
_zsh_valid_fpath=()
for _dir in "${_zsh_extra_fpath[@]}"; do
  [[ -d "$_dir" ]] && _zsh_valid_fpath+=("$_dir")
done
fpath=("${_zsh_valid_fpath[@]}" $fpath)
unset _zsh_extra_fpath _zsh_valid_fpath _dir

for _fn in "$ZDOTDIR/functions/"*(N.:t); do
  autoload -Uz "$_fn"
done
unset _fn

zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
zstyle ':completion:*' menu select
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"

autoload -Uz compinit
compinit -d "$XDG_CACHE_HOME/zsh/zcompdump-${ZSH_VERSION}"

# Bun completions (when installed via Bun's own installer)
[[ -s "$HOME/.bun/_bun" ]] && source "$HOME/.bun/_bun"

# Modular config
[[ -r "$ZDOTDIR/conf.d/aliases.zsh" ]] && source "$ZDOTDIR/conf.d/aliases.zsh"
[[ -r "$ZDOTDIR/conf.d/fzf.zsh" ]] && source "$ZDOTDIR/conf.d/fzf.zsh"

# Tool initializations (fzf before atuin so Atuin owns Ctrl-R)
(( $+commands[mise] )) && eval "$(mise activate zsh)"
(( $+commands[fzf] )) && source <(fzf --zsh)
(( $+commands[atuin] )) && eval "$(atuin init zsh)"
(( $+commands[starship] )) && eval "$(starship init zsh)"

# Fish-like plugins via Homebrew (syntax highlighting must be sourced last)
if (( $+commands[atuin] )); then
  _zsh_autosuggest_strategy_atuin() {
    emulate -L zsh
    typeset -g suggestion
    [[ -n "$1" ]] || return
    suggestion="$(atuin search --limit 1 --cmd-only --search-mode prefix -- "$1" 2>/dev/null)"
  }
  ZSH_AUTOSUGGEST_STRATEGY=(atuin)
fi

[[ -n "$_brew_prefix" && -r "$_brew_prefix/share/zsh-autosuggestions/zsh-autosuggestions.zsh" ]] && \
  source "$_brew_prefix/share/zsh-autosuggestions/zsh-autosuggestions.zsh"

if [[ -n "$_brew_prefix" && -r "$_brew_prefix/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]]; then
  source "$_brew_prefix/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
  ZSH_HIGHLIGHT_STYLES[arg0]='fg=blue'
  ZSH_HIGHLIGHT_STYLES[precommand]='fg=blue,underline'
  ZSH_HIGHLIGHT_STYLES[autodirectory]='fg=blue,underline'
  ZSH_HIGHLIGHT_STYLES[suffix-alias]='fg=blue,underline'
  ZSH_HIGHLIGHT_STYLES[redirection]='fg=cyan,bold'
  ZSH_HIGHLIGHT_STYLES[path]='fg=cyan,underline'
  ZSH_HIGHLIGHT_STYLES[path_prefix]='none'
fi

unset _brew_prefix
