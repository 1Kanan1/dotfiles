typeset -U path PATH

_zsh_user_paths=(
  "$HOME/.local/bin"
  "$HOME/.cargo/bin"
  "/opt/homebrew/opt/rustup/bin"
  "$HOME/.bun/bin"
  "$HOME/.antigravity-ide/antigravity-ide/bin"
  "$HOME/.pyenv/shims"
  "$HOME/.pyenv/bin"
  "/opt/homebrew/opt/postgresql@16/bin"
  "/opt/homebrew/opt/openjdk@21/bin"
  "/opt/homebrew/opt/openjdk/bin"
  "/opt/homebrew/bin"
  "/opt/homebrew/sbin"
  "/usr/local/bin"
)

_zsh_existing_paths=()
for _p in "${_zsh_user_paths[@]}"; do
  [[ -d "$_p" ]] && _zsh_existing_paths+=("$_p")
done
path=("${_zsh_existing_paths[@]}" $path)
unset _zsh_user_paths _zsh_existing_paths _p
