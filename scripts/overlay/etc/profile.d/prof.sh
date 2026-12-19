export TERM='xterm-256color'
export EDITOR=/usr/bin/nano

# пользовательские и диагностические скрипты образа
export PATH="/myscripts:$PATH"

export HISTCONTROL=ignoreboth:erasedups
export HISTIGNORE='ls:ps:history*'
export HISTTIMEFORMAT='%d.%m.%Y %H:%M:%S: '

export PAGER="less"
alias grep="grep --color=auto"
alias ip="ip -color=auto"

# проверка, чтобы после этого условия команды echo не срабатывали для неинтерактивных сессий
[ -z "$PS1" ] && return

echo ""
