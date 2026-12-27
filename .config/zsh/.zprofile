# Login shell setup (runs after macOS /etc/zprofile path_helper)

if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv zsh)"
elif [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
  eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv zsh)"
fi

if [[ -r "$ZDOTDIR/conf.d/paths.zsh" ]]; then
  source "$ZDOTDIR/conf.d/paths.zsh"
fi

# OrbStack CLI integration
if [[ -r "$HOME/.orbstack/shell/init.zsh" ]]; then
  source "$HOME/.orbstack/shell/init.zsh"
fi

# Non-interactive login shells get mise shims; interactive shells activate mise in .zshrc
if [[ ! -o interactive ]] && (( $+commands[mise] )); then
  eval "$(mise activate zsh --shims)"
fi
