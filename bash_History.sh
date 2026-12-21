#!/bin/bash

set -euo pipefail

# ==========================================
# ROOT CHECK
# ==========================================

if [[ $EUID -ne 0 ]]; then
    echo "ERROR: Run as root"
    exit 1
fi

ROOT_HOME="$(getent passwd root | cut -d: -f6)"

BASHRC="${ROOT_HOME}/.bashrc"
TMUX_CONF="/etc/tmux.conf"
TMUX_URL="https://raw.githubusercontent.com/anatolmales/linuxinstall/main/tmux.conf"

DATE=$(date +%F_%H-%M-%S)

# ==========================================
# OS DETECTION
# ==========================================

OS_NAME="Unknown Linux"

if [[ -f /etc/os-release ]]; then
    source /etc/os-release
    OS_NAME="${PRETTY_NAME:-Linux}"
fi

echo "=========================================="
echo "  Bash and tmux setup"
echo "  Server: $(hostname -f 2>/dev/null || hostname)"
echo "  OS: ${OS_NAME}"
echo "=========================================="

# ==========================================
# PACKAGE MANAGER
# ==========================================

if command -v apt-get >/dev/null 2>&1; then
    PKG_MANAGER="apt"

elif command -v dnf >/dev/null 2>&1; then
    PKG_MANAGER="dnf"

elif command -v yum >/dev/null 2>&1; then
    PKG_MANAGER="yum"

else
    echo "ERROR: Unsupported package manager"
    exit 1
fi

install_packages() {
    case "$PKG_MANAGER" in
        apt)
            apt-get update
            DEBIAN_FRONTEND=noninteractive \
                apt-get install -y "$@"
            ;;
        dnf)
            dnf install -y "$@"
            ;;
        yum)
            yum install -y "$@"
            ;;
    esac
}

# ==========================================
# INSTALL PACKAGES
# ==========================================

PACKAGES=()

for PACKAGE in tmux wget; do
    if ! command -v "$PACKAGE" >/dev/null 2>&1; then
        PACKAGES+=("$PACKAGE")
    fi
done

if [[ ${#PACKAGES[@]} -gt 0 ]]; then
    echo ">>> Установка пакетов: ${PACKAGES[*]}"
    install_packages "${PACKAGES[@]}"
fi

# ==========================================
# DEFAULT SHELL
# ==========================================

echo ">>> Настройка оболочки по умолчанию"

if [[ ! -x /bin/bash ]]; then
    echo "ERROR: /bin/bash not found"
    exit 1
fi

CURRENT_SHELL="$(getent passwd root | cut -d: -f7)"

if [[ "$CURRENT_SHELL" != "/bin/bash" ]]; then
    usermod -s /bin/bash root
    echo ">>> Shell изменён: $CURRENT_SHELL -> /bin/bash"
else
    echo ">>> Bash уже установлен по умолчанию"
fi

# ==========================================
# BACKUP
# ==========================================

echo ">>> Резервное копирование"

touch "$BASHRC"

cp -a "$BASHRC" "${BASHRC}.backup-${DATE}"

if [[ -f "$TMUX_CONF" ]]; then
    cp -a "$TMUX_CONF" "${TMUX_CONF}.backup-${DATE}"
fi

WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT

# ==========================================
# TMUX CONFIGURATION
# ==========================================

echo ">>> Загрузка конфигурации tmux"

wget -q --timeout=15 --tries=3 \
    -O "$WORK/tmux.conf" "$TMUX_URL"

if [[ ! -s "$WORK/tmux.conf" ]]; then
    echo "ERROR: Empty tmux configuration"
    exit 1
fi

# ==========================================
# BASH CONFIGURATION
# ==========================================

echo ">>> Настройка Bash"

# Удаление предыдущего управляемого блока
sed \
    -e '/^# BEGIN MALES BASH CONFIG$/,/^# END MALES BASH CONFIG$/d' \
    "$BASHRC" > "$WORK/bashrc"

# Удаление отдельных строк старой конфигурации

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

    # Bash >= 5.1 поддерживает PROMPT_COMMAND
    # в виде массива.
    # Для старых версий используем строку.

    if [[ "${PROMPT_COMMAND[*]-}" != *"history -a"* ]]; then

        if (( BASH_VERSINFO[0] > 5 ||
              (BASH_VERSINFO[0] == 5 &&
               BASH_VERSINFO[1] >= 1) )); then

            PROMPT_COMMAND=(
                "${PROMPT_COMMAND[@]}"
                'history -a'
            )

        else

            PROMPT_COMMAND="${PROMPT_COMMAND:+${PROMPT_COMMAND}$'\n'}history -a"

        fi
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

# ==========================================
# SYNTAX CHECK
# ==========================================

echo ">>> Проверка синтаксиса Bash"

bash -n "$WORK/bashrc"

# ==========================================
# APPLY CONFIGURATION
# ==========================================

cat "$WORK/bashrc" > "$BASHRC"

install -o root -g root -m 644 \
    "$WORK/tmux.conf" "$TMUX_CONF"

# ==========================================
# RELOAD TMUX
# ==========================================

if tmux list-sessions >/dev/null 2>&1; then

    if tmux source-file "$TMUX_CONF"; then
        echo ">>> Конфигурация tmux обновлена"
    else
        echo "WARNING: Ошибка применения tmux.conf"
    fi

fi

# ==========================================
# RESULT
# ==========================================

echo
echo "=========================================="
echo "  Настройка завершена"
echo "=========================================="
echo "  OS:       ${OS_NAME}"
echo "  Shell:    $(getent passwd root | cut -d: -f7)"
echo "  Bash:     ${BASH_VERSION}"
echo "  Tmux:     $(tmux -V)"
echo "  Bashrc:   ${BASHRC}"
echo "  Tmux:     ${TMUX_CONF}"
echo "  Backup:   ${BASHRC}.backup-${DATE}"
echo "=========================================="
echo
echo "Для применения выполните:"
echo "exec /bin/bash"
