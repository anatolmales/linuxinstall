#!/bin/bash

BASHRC="$HOME/.bashrc"

# Массив строк для добавления
LINES=(
"alias tm='tmux attach || tmux new'"
'export HISTTIMEFORMAT="%h %d %H:%M:%S "'
'export HISTFILESIZE=5000'
'shopt -s histappend'
'PROMPT_COMMAND="history -a"'
)

echo ">>> Настройка ~/.bashrc ..."

# Проверка и добавление строк, если их нет
for LINE in "${LINES[@]}"; do
    if ! grep -qxF "$LINE" "$BASHRC"; then
        echo "$LINE" >> "$BASHRC"
        echo "Добавлено: $LINE"
    else
        echo "Пропущено (уже есть): $LINE"
    fi
done

# Применение изменений
if [[ "$0" == "bash" || "$0" == "-bash" ]]; then
    # Если скрипт запущен через source
    source "$BASHRC"
else
    # Если скрипт запущен напрямую
    exec bash
fi
wget -O /etc/tmux.conf https://raw.githubusercontent.com/anatolmales/linuxinstall/main/tmux.conf


cat >> /root/.bashrc <<'EOF'

# Custom FQDN prompt
if [[ $- == *i* ]]; then
    SERVER_FQDN="$(hostname -f 2>/dev/null || hostname)"
    PS1='\[\e[1;31m\]\u\[\e[0m\]@\[\e[1;36m\]'"$SERVER_FQDN"'\[\e[0m\]:\[\e[1;33m\]\w\[\e[0m\]\$ '
fi
EOF

source /root/.bashrc

echo ">>> Настройка завершена!"
