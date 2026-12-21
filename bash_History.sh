#!/bin/bash

set -euo pipefail

BASHRC="$HOME/.bashrc"
TMUX_CONF="/etc/tmux.conf"
TMUX_URL="https://raw.githubusercontent.com/anatolmales/linuxinstall/main/tmux.conf"
DATE=$(date +%F_%H-%M-%S)

echo "=========================================="
echo "  Bash and tmux setup"
echo "  Server: $(hostname -f 2>/dev/null || hostname)"
echo "=========================================="
chsh -s /bin/bash root

# Проверка прав
if [[ $EUID -ne 0 ]]; then
    echo "ERROR: Run as root"
    exit 1
fi

# Установка необходимых пакетов
if ! command -v tmux >/dev/null ||
   ! command -v wget >/dev/null; then
    apt-get update
    apt-get install -y tmux wget
fi

# Резервное копирование
touch "$BASHRC"

cp -a "$BASHRC" "${BASHRC}.backup-${DATE}"

if [[ -f "$TMUX_CONF" ]]; then
    cp -a "$TMUX_CONF" "${TMUX_CONF}.backup-${DATE}"
fi

# Временные файлы
WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT

echo ">>> Настройка tmux"

wget -q --timeout=15 --tries=3 \
    -O "$WORK/tmux.conf" "$TMUX_URL"

test -s "$WORK/tmux.conf"

install -o root -g root -m 644 \
    "$WORK/tmux.conf" "$TMUX_CONF"

echo ">>> Настройка Bash"

# Удаление предыдущей версии управляемого блока
sed \
    -e '/^# BEGIN MALES BASH CONFIG$/,/^# END MALES BASH CONFIG$/d' \
    -e '/^# Custom FQDN prompt$/,/^fi$/d' \
    "$BASHRC" > "$WORK/bashrc"

# Удаление строк старой версии скрипта
LINES=(
    "alias tm='tmux attach || tmux new'"
    'export HISTTIMEFORMAT="%h %d %H:%M:%S "'
    'export HISTFILESIZE=5000'
    'shopt -s histappend'
    'PROMPT_COMMAND="history -a"'
)

for LINE in "${LINES[@]}"; do
    awk -v line="$LINE" '$0 != line' \
        "$WORK/bashrc" > "$WORK/bashrc.tmp"

    mv "$WORK/bashrc.tmp" "$WORK/bashrc"
done

cat >> "$WORK/bashrc" <<'EOF'

# BEGIN MALES BASH CONFIG

if [[ $- == *i* ]]; then

    # ==========================================
    # TMUX
    # ==========================================

    alias tm='tmux attach || tmux new'

    # ==========================================
    # HISTORY
    # ==========================================

    export HISTTIMEFORMAT="%d.%m.%Y %H:%M:%S "
    export HISTSIZE=50000
    export HISTFILESIZE=100000
    export HISTCONTROL=ignoreboth

    shopt -s histappend
    shopt -s checkwinsize

    # Запись истории после каждой команды
    # Сохраняем существующие обработчики PROMPT_COMMAND

    if [[ "${PROMPT_COMMAND[*]-}" != *"history -a"* ]]; then
        PROMPT_COMMAND+=('history -a')
    fi

    # ==========================================
    # SERVER IDENTIFICATION
    # ==========================================

    SERVER_FQDN="$(hostname -f 2>/dev/null || hostname)"

    if command -v pmgversion >/dev/null 2>&1; then
        HOST_COLOR=33

    elif command -v pveversion >/dev/null 2>&1; then
        HOST_COLOR=35

    elif command -v proxmox-backup-manager >/dev/null 2>&1; then
        HOST_COLOR=34

    elif command -v dovecot >/dev/null 2>&1; then
        HOST_COLOR=32

    else
        case "${SERVER_FQDN%%.*}" in
            mail*)      HOST_COLOR=32 ;;
            mx*|pmg*)   HOST_COLOR=33 ;;
            pve*)       HOST_COLOR=35 ;;
            pbs*)       HOST_COLOR=34 ;;
            *)          HOST_COLOR=36 ;;
        esac
    fi

    # ==========================================
    # USER COLOR
    # ==========================================

    if [[ $EUID -eq 0 ]]; then
        USER_COLOR=31
    else
        USER_COLOR=32
    fi

    # ==========================================
    # PROMPT
    # ==========================================

    PS1='\[\e[1;'"${USER_COLOR}"'m\]\u'
    PS1+='\[\e[0m\]@'
    PS1+='\[\e[1;'"${HOST_COLOR}"'m\]${SERVER_FQDN}'
    PS1+='\[\e[0m\]:'
    PS1+='\[\e[1;33m\]\w'
    PS1+='\[\e[0m\]\$ '

fi

# END MALES BASH CONFIG
EOF

# Проверка синтаксиса
bash -n "$WORK/bashrc"

# Применение
cat "$WORK/bashrc" > "$BASHRC"

# Обновление существующего tmux
if tmux list-sessions >/dev/null 2>&1; then
    if tmux source-file "$TMUX_CONF"; then
        echo ">>> Конфигурация tmux обновлена"
    else
        echo "WARNING: Ошибка применения tmux.conf"
    fi
fi

echo
echo "=========================================="
echo "  Настройка завершена"
echo "  Backup: ${BASHRC}.backup-${DATE}"
echo "=========================================="
echo
echo "Для применения выполните:"
echo "source ~/.bashrc"
