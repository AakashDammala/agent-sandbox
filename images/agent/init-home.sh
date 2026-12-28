#!/bin/bash
# Set up the sandbox's home (/home/agent, kept on the host) the first time. Safe to run again:
# it only adds what is missing. Run by `asb new`/`asb rebuild` with the files the sandbox's
# agents read instructions from (relative to the home, from tools.json, e.g.
# .claude/CLAUDE.md, .codex/AGENTS.md); asb itself copies or installs the agents.
set -euo pipefail
cd "$HOME"

[ -f .bashrc ] || cp /etc/skel/.bashrc .bashrc
[ -f .profile ] || cp /etc/skel/.profile .profile
mkdir -p .local/bin

if ! grep -q "# agent-sandbox" .bashrc; then
    cat >> .bashrc <<'EOT'

# agent-sandbox
export PATH="$HOME/.local/bin:$PATH"
PS1='\[\e[2m\][sandbox ${AGENT_NAME:-?}]\[\e[0m\] \w \$ '
alias ll='ls -lh' la='ls -lhA'
EOT
fi

[ -f .tmux.conf ] || cat > .tmux.conf <<'EOT'
set -g mouse on
set -g history-limit 50000
set -g default-terminal "tmux-256color"
set -g status-style "bg=default,fg=colour244"
set -g status-left "[sandbox #{session_name}] "
set -g status-right "Ctrl+B  D: detach  C: new window  S: sessions"
EOT

# What each agent should know about where it is (only where the user hasn't written their own)
for notes in "$@"; do
    case $notes in /*|*..*) continue ;; esac
    mkdir -p "$(dirname "$notes")"
    [ -e "$notes" ] || cp /opt/agent/sandbox-AGENTS.md "$notes"
done
