export FZF_CTRL_T_OPTS="
  --height=40%
  --border none
  --pointer ▶
  --marker ⇒
  --preview '
    if [ -d {} ]; then
      eza -a --color=always --icons --tree --level=2 --git-ignore {}
    elif [ -f {} ]; then
      bat --color=always --style=changes,numbers --line-range :500 {}
    else
      echo \"Not a valid file or directory\"
    fi'"

if (( $+commands[fzf] )); then
  source <(fzf --zsh)

  # Parse the current LBUFFER token into root dir + fzf query (like fzf --fish)
  __fzf_parse_lbuffer() {
    emulate -L zsh
    setopt extendedglob no_aliases

    _fzf_before="$LBUFFER"
    _fzf_prefix=""
    _fzf_dir="."
    _fzf_query=""

    if [[ -z "$LBUFFER" || "$LBUFFER" =~ '(^|[^\\])(\\\\)*[[:space:]]$' ]]; then
      return 0
    fi

    local -a tokens=(${(z)LBUFFER})
    (( ${#tokens} )) || return 0
    local raw="${tokens[-1]}"

    case "$raw" in
      '|'|'||'|'&'|'&&'|';'|';;'|'('|')'|'<'|'>'|'>>'|'<<'|'<<<'|'2>'|'&>')
        return 0
        ;;
    esac

    _fzf_before="${LBUFFER%"$raw"}"

    if [[ "$_fzf_before" != *" -- "* && "$raw" =~ '^(--?[[:alnum:]_-]+=)(.*)$' ]]; then
      _fzf_prefix="${match[1]}"
      raw="${match[2]}"
    fi

    local unquoted="${(Q)raw}"
    [[ -n "$unquoted" ]] || return 0

    local expanded="$unquoted"
    if [[ "$expanded" == "~" || "$expanded" == "~/"* ]]; then
      expanded="${HOME}${expanded#\~}"
    elif [[ "$expanded" == '$HOME' || "$expanded" == '$HOME/'* ]]; then
      expanded="${HOME}${expanded#\$HOME}"
    fi

    expanded="${expanded//\/##//}"
    if [[ "$expanded" != "/" ]]; then
      expanded="${expanded%/}"
    fi

    local dir="$expanded"
    while [[ ! -d "$dir" ]]; do
      if [[ "$dir" != */* ]]; then
        dir="."
        break
      fi
      dir="${dir%/*}"
      [[ -z "$dir" ]] && dir="/"
    done

    _fzf_dir="$dir"

    if [[ "$dir" == "." && "$expanded" != "." && "$expanded" != "./"* ]]; then
      _fzf_query="$expanded"
    elif [[ "$dir" == "/" ]]; then
      _fzf_query="${expanded#/}"
    else
      _fzf_query="${expanded#"$dir"}"
      _fzf_query="${_fzf_query#/}"
    fi
  }

  # Run fzf synchronously in foreground (never via < <(...) process substitution,
  # which backgrounds fzf and blocks /dev/tty with SIGTTIN).
  __fzf_select_path() {
    setopt localoptions pipefail no_aliases 2>/dev/null
    local prefix="$1" dir="$2" query="$3"
    local item
    local fzf_opts
    fzf_opts=$(__fzf_defaults "--reverse --walker=file,dir,follow,hidden --scheme=path" "${FZF_CTRL_T_OPTS-} -m --print0")

    if [[ -n "${FZF_CTRL_T_COMMAND:-}" ]]; then
      FZF_DEFAULT_COMMAND="$FZF_CTRL_T_COMMAND" \
      FZF_DEFAULT_OPTS="$fzf_opts" \
      FZF_DEFAULT_OPTS_FILE='' $(__fzfcmd) --query="$query" < /dev/tty | while IFS= read -r -d '' item; do
        printf '%s%s ' "$prefix" "${(q)item}"
      done
    else
      FZF_DEFAULT_COMMAND='' \
      FZF_DEFAULT_OPTS="$fzf_opts" \
      FZF_DEFAULT_OPTS_FILE='' $(__fzfcmd) --walker-root="$dir" --query="$query" < /dev/tty | while IFS= read -r -d '' item; do
        printf '%s%s ' "$prefix" "${(q)item}"
      done
    fi
    local ret=$?
    echo
    return $ret
  }

  # Path-aware CTRL-T: start fzf in the longest existing dir of the current token
  fzf-file-widget() {
    local _fzf_before _fzf_prefix _fzf_dir _fzf_query
    __fzf_parse_lbuffer
    local selected
    selected="$(__fzf_select_path "$_fzf_prefix" "$_fzf_dir" "$_fzf_query")"
    local ret=$?
    if [[ -n "$selected" ]]; then
      LBUFFER="${_fzf_before}${selected}"
    fi
    zle reset-prompt
    return $ret
  }

  # Path-aware ALT-C: start fzf in the longest existing dir of the current token
  fzf-cd-widget() {
    setopt localoptions pipefail no_aliases 2>/dev/null
    local _fzf_before _fzf_prefix _fzf_dir _fzf_query
    __fzf_parse_lbuffer

    local fzf_opts
    fzf_opts=$(__fzf_defaults "--reverse --walker=dir,follow,hidden --scheme=path" "${FZF_ALT_C_OPTS-} +m")

    local dir
    if [[ -n "${FZF_ALT_C_COMMAND:-}" ]]; then
      dir="$(FZF_DEFAULT_COMMAND="$FZF_ALT_C_COMMAND" FZF_DEFAULT_OPTS="$fzf_opts" FZF_DEFAULT_OPTS_FILE='' $(__fzfcmd) --query="$_fzf_query" < /dev/tty)"
    else
      dir="$(FZF_DEFAULT_COMMAND='' FZF_DEFAULT_OPTS="$fzf_opts" FZF_DEFAULT_OPTS_FILE='' $(__fzfcmd) --walker-root="$_fzf_dir" --query="$_fzf_query" < /dev/tty)"
    fi

    if [[ -z "$dir" ]]; then
      zle redisplay
      return 0
    fi

    dir=$(builtin cd -q >/dev/null -- "$dir" && echo "$PWD" || echo "$dir")
    LBUFFER="${_fzf_before}${_fzf_prefix}"
    zle push-line
    BUFFER="builtin cd -- ${(q)dir}"
    zle accept-line
    local ret=$?
    unset dir
    zle reset-prompt
    return $ret
  }
fi
