# .bashrc

# global definitions
if [ -f /etc/bashrc ]; then
  . /etc/bashrc
fi

# PATH
if ! [[ "$PATH" =~ "$HOME/.local/bin:$HOME/bin:" ]]; then
  PATH="$HOME/.local/bin:$HOME/bin:$PATH"
fi
PATH="$HOME/go/bin:/usr/local/go/bin:/opt/nvim-linux-x86_64/bin:$PATH"
export PATH

# git branch in prompt
if [ -f /usr/share/git-core/contrib/completion/git-prompt.sh ]; then
  source /usr/share/git-core/contrib/completion/git-prompt.sh
fi

if [ -f /etc/bash_completion.d/git-prompt ]; then
  source /etc/bash_completion.d/git-prompt
fi

# color
COLOR_RESET='\[\033[00m\]'
# 00 for normal; 01 for bold
COLOR_USER='\[\033[00;32m\]' # Green
COLOR_PATH='\[\033[00;34m\]' # Blue
COLOR_GIT='\[\033[00;33m\]'  # Yellow
COLOR_ERR='\[\033[00;31m\]'  # Red

# prompt
PS1="${COLOR_USER}\u@\H${COLOR_RESET} ${COLOR_PATH}\w ${COLOR_GIT}"'$(__git_ps1 " <%s>")'"${COLOR_RESET}\n"
PS1+='$(if [[ $? -ne 0 ]]; then echo "'"${COLOR_ERR}\$${COLOR_RESET}"'"; else echo "\$"; fi) '

# history
HISTFILE="$HOME/.bash_history"
HISTSIZE=10000000
HIST_STAMPS="dd.mm.yyyy"
SAVEHIST=10000000
HISTORY_IGNORE="(ls|cd|pwd|exit)*"
HISTCONTROL=ignoreboth

# aliases
alias vim="nvim"
alias lg="lazygit"
alias la="ls -la"
alias nix-shell="TMPDIR=/tmp LANG=C.UTF-8 LC_ALL=C.UTF-8 nix-shell"

# helpers
venv() {
  venv_dirs=(".venv" "venv")
  if [ -v VIRTUAL_ENV ]; then
    deactivate
  else
    for venv_dir in $venv_dirs; do
      if test -f "$venv_dir/bin/activate"; then
        source "$venv_dir/bin/activate"
      fi
    done
  fi
}

wrk() {
  SESSION="work"

  tmux has-session -t "$SESSION" 2>/dev/null && {
    tmux attach -t "$SESSION"
  }

  tmux new-session -d -s "$SESSION" -n code
  tmux new-window -t "$SESSION:2" -n random
  tmux new-window -t "$SESSION:3" -n cli

  tmux select-window -t "$SESSION:1"
  tmux attach -t "$SESSION"
}

ewrk() {
  SESSION="work"

  tmux has-session -t "$SESSION" 2>/dev/null && {
    tmux kill-session -t "$SESSION"
  }
}

# tools
if [ -d $HOME/.nvm ]; then
  export NVM_DIR="$HOME/.nvm"
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"                   # This loads nvm
  [ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion" # This loads nvm bash_completion
fi

if [ -d $HOME/.cargo/env ]; then
  . "$HOME/.cargo/env"
fi

if [ -f /usr/sbin/fzf ]; then
  eval "$(fzf --bash)"
fi

# opencode
export PATH=/home/mr/.opencode/bin:$PATH

. "$HOME/.atuin/bin/env"

eval "$(atuin init bash)"
eval "$(direnv hook bash)"
