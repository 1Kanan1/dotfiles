export STARSHIP_CONFIG="$HOME/.config/starship/starship.toml"
export EDITOR="nvim"
export LESS="--mouse"
export EZA_CONFIG_DIR="$HOME/.config/eza"
export MANPAGER="nvim +Man!"
export BAT_THEME="TwoDark"
export PYTHONPYCACHEPREFIX="/tmp/__pycache__/"
export DISABLE_TELEMETRY=1
export AGY_CLI_GRAPHICS="kitty"

# PostgreSQL@16 flags
export LDFLAGS="-L/opt/homebrew/opt/postgresql@16/lib"
export CPPFLAGS="-I/opt/homebrew/opt/postgresql@16/include"
export PKG_CONFIG_PATH="/opt/homebrew/opt/postgresql@16/lib/pkgconfig"

# Bun setup
export BUN_INSTALL="$HOME/.bun"

export PGDATA="$HOME/pgdata"

# Keep REPL and tool histories out of $HOME
export SHELL_SESSIONS_DISABLE=1
export LESSHISTFILE="$XDG_STATE_HOME/history/less"
export NODE_REPL_HISTORY="$XDG_STATE_HOME/history/node"
export PSQL_HISTORY="$XDG_STATE_HOME/history/psql"
export PYTHON_HISTORY="$XDG_STATE_HOME/history/python"
export SQLITE_HISTORY="$XDG_STATE_HOME/history/sqlite"
export REDISCLI_HISTFILE="$XDG_STATE_HOME/history/redis"
