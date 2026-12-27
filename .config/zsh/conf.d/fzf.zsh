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
