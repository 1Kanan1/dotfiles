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
# Match Fish/Bash word boundaries so Option+Delete stops at /, -, ., _, =
WORDCHARS=''
[[ -n "${key[Delete]:-}" ]] && bindkey "${key[Delete]}" delete-char
[[ -n "${key[Home]:-}" ]] && bindkey "${key[Home]}" beginning-of-line
[[ -n "${key[End]:-}" ]] && bindkey "${key[End]}" end-of-line
bindkey '^[[3~' delete-char
bindkey '^[[H' beginning-of-line
bindkey '^[[F' end-of-line
bindkey '^[[1;3D' backward-word
bindkey '^[[1;3C' forward-word
bindkey '^U' backward-kill-line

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
zstyle ':completion:*' menu no
zstyle ':completion:*:descriptions' format '[%d]'
zstyle ':completion:*:git-checkout:*' sort false
zstyle ':completion:*' list-colors "${(s.:.):-${LS_COLORS:-di=1;34:ln=35:so=32:pi=33:ex=32:bd=34;46:cd=34;43:su=30;41:sg=30;46:tw=30;42:ow=30;43}}"

autoload -Uz compinit
compinit -d "$XDG_CACHE_HOME/zsh/zcompdump-${ZSH_VERSION}"

# Bun completions (when installed via Bun's own installer)
[[ -s "$HOME/.bun/_bun" ]] && source "$HOME/.bun/_bun"

# Modular config
[[ -r "$ZDOTDIR/conf.d/aliases.zsh" ]] && source "$ZDOTDIR/conf.d/aliases.zsh"

# Tool initializations (fzf before atuin so Atuin owns Ctrl-R; fzf-tab after compinit and before autosuggestions)
(( $+commands[mise] )) && eval "$(mise activate zsh)"
[[ -r "$ZDOTDIR/conf.d/fzf.zsh" ]] && source "$ZDOTDIR/conf.d/fzf.zsh"
(( $+commands[atuin] )) && eval "$(atuin init zsh)"
(( $+commands[starship] )) && eval "$(starship init zsh)"

if [[ -n "$_brew_prefix" && -r "$_brew_prefix/opt/fzf-tab/share/fzf-tab/fzf-tab.zsh" ]]; then
  source "$_brew_prefix/opt/fzf-tab/share/fzf-tab/fzf-tab.zsh"
  zstyle ':fzf-tab:*' fzf-flags --height=40% --border=none --pointer=▶ --marker=⇒
  zstyle ':fzf-tab:complete:cd:*' fzf-preview 'eza -1 --color=always --icons=always $realpath'
fi

# Fish-like plugins via Homebrew (syntax highlighting must be sourced last)
if (( $+commands[atuin] )); then
  # Skip Atuin suggestions pointing at deleted directories (auto_cd or cd)
  _zsh_autosuggest_path_valid() {
    emulate -L zsh
    setopt no_aliases
    local cmd="$1"
    [[ "$cmd" == *$'\n'* ]] && return 0

    local -a words=(${(z)cmd})
    (( ${#words} )) || return 0

    local target="" check_exec=0
    if (( ${#words} == 1 )) && [[ "${words[1]}" == */* || "${words[1]}" == "~" || "${words[1]}" == "." || "${words[1]}" == ".." ]]; then
      target="${words[1]}"
      check_exec=1
    elif [[ "${words[1]}" == "cd" ]]; then
      local w
      for w in "${words[@]:1}"; do
        [[ "$w" == "--" ]] && continue
        [[ "$w" == -* || "$w" == '&&' || "$w" == '||' || "$w" == ';' || "$w" == '|' ]] && return 0
        target="$w"
        break
      done
    else
      return 0
    fi

    [[ -n "$target" ]] || return 0
    target="${(Q)target}"
    if [[ "$target" == "~" || "$target" == "~/"* ]]; then
      target="${HOME}${target#\~}"
    elif [[ "$target" == '$HOME' || "$target" == '$HOME/'* ]]; then
      target="${HOME}${target#\$HOME}"
    fi

    if (( check_exec )); then
      [[ -d "$target" || -x "$target" ]]
    else
      [[ -d "$target" ]]
    fi
  }

  if (( $+commands[sqlite3] )) && [[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/atuin/.history.db" ]]; then
    zmodload -F zsh/stat b:zstat
    autoload -Uz add-zsh-hook

    typeset -ga _atuin_hist=()
    typeset -g _atuin_db="${XDG_CONFIG_HOME:-$HOME/.config}/atuin/.history.db"
    typeset -g _atuin_mtime=""

    _atuin_db_stamp() {
      emulate -L zsh
      local -a s1 s2
      zstat -A s1 +mtime "$_atuin_db" 2>/dev/null
      zstat -A s2 +mtime "${_atuin_db}-wal" 2>/dev/null
      REPLY="${s1[1]:-0}:${s2[1]:-0}"
    }

    _atuin_hist_refresh() {
      emulate -L zsh
      local REPLY
      _atuin_db_stamp
      [[ "$REPLY" == "$_atuin_mtime" ]] && return
      local raw
      raw=$(sqlite3 -readonly -cmd ".timeout 200" -list -newline $'\x1e' "$_atuin_db" \
        "SELECT command FROM history WHERE deleted_at IS NULL GROUP BY command ORDER BY MAX(timestamp) DESC;" 2>/dev/null) || return
      [[ -n "$raw" ]] || return
      _atuin_mtime="$REPLY"
      _atuin_hist=(${(ps:\x1e:)raw})
    }

    _atuin_hist_preexec() {
      emulate -L zsh
      [[ -n "$1" && "$1" != " "* ]] || return
      local pat="${(b)1}"
      _atuin_hist=("$1" "${(@)_atuin_hist:#${~pat}}")
    }

    add-zsh-hook precmd _atuin_hist_refresh
    add-zsh-hook preexec _atuin_hist_preexec
    _atuin_hist_refresh

    _zsh_autosuggest_strategy_atuin() {
      emulate -L zsh
      typeset -g suggestion
      [[ -n "$1" ]] || return

      local pat="${(b)1}?*"
      local -a matches=(${(M)_atuin_hist:#${~pat}})
      local m
      for m in "${matches[@]}"; do
        if _zsh_autosuggest_path_valid "$m"; then
          suggestion="$m"
          return 0
        fi
      done
      unset suggestion
    }
  else
    _zsh_autosuggest_strategy_atuin() {
      emulate -L zsh
      typeset -g suggestion
      [[ -n "$1" ]] || return

      local -a matches=()
      local item
      while IFS= read -r -d '' item; do
        matches+=("$item")
      done < <(atuin search --limit 15 --cmd-only --print0 --search-mode prefix -- "$1" 2>/dev/null)

      # Atuin outputs newest last; walk backwards and pick first valid longer match
      local i
      for (( i = ${#matches}; i >= 1; i-- )); do
        [[ "${matches[i]}" == "$1" ]] && continue
        if _zsh_autosuggest_path_valid "${matches[i]}"; then
          suggestion="${matches[i]}"
          return 0
        fi
      done
      unset suggestion
    }
  fi
  ZSH_AUTOSUGGEST_STRATEGY=(atuin)
fi

[[ -n "$_brew_prefix" && -r "$_brew_prefix/share/zsh-autosuggestions/zsh-autosuggestions.zsh" ]] && \
  source "$_brew_prefix/share/zsh-autosuggestions/zsh-autosuggestions.zsh"

# Must unset after sourcing (zsh-autosuggestions checks ${+ZSH_AUTOSUGGEST_USE_ASYNC});
# in-memory lookups take <1ms, so sync mode avoids per-keystroke subshell forks.
(( $+functions[_atuin_hist_refresh] )) && unset ZSH_AUTOSUGGEST_USE_ASYNC

if (( $+ZSH_AUTOSUGGEST_CLEAR_WIDGETS )); then
  ZSH_AUTOSUGGEST_CLEAR_WIDGETS+=(fzf-tab-complete)
fi

if [[ -n "$_brew_prefix" && -r "$_brew_prefix/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]]; then
  source "$_brew_prefix/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
  ZSH_HIGHLIGHT_STYLES[unknown-token]='fg=red'
  ZSH_HIGHLIGHT_STYLES[arg0]='fg=blue'
  ZSH_HIGHLIGHT_STYLES[precommand]='fg=blue,underline'
  ZSH_HIGHLIGHT_STYLES[autodirectory]='fg=blue,underline'
  ZSH_HIGHLIGHT_STYLES[suffix-alias]='fg=blue,underline'
  ZSH_HIGHLIGHT_STYLES[redirection]='fg=cyan,bold'
  ZSH_HIGHLIGHT_STYLES[path]='fg=cyan,underline'
  ZSH_HIGHLIGHT_STYLES[path_prefix]='none'
fi

unset _brew_prefix
