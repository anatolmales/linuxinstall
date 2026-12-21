#!/bin/bash

set -euo pipefail

usage() {
    cat <<'HELP'
Usage: bash setup-bash-tmux.sh [TMUX_CONFIG]

TMUX_CONFIG: local tmux.conf file or HTTPS URL.
By default, tmux.conf is downloaded from the GitHub repository.
Run as root or with sudo.

Supported package managers: apt, dnf, yum.
HELP
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac
if (( $# > 1 )); then
    usage >&2
    exit 1
fi

if (( EUID != 0 )); then
    echo "ERROR: Run as root" >&2
    exit 1
fi

ROOT_HOME="$(getent passwd root | cut -d: -f6)"
[[ -n "$ROOT_HOME" && -d "$ROOT_HOME" ]] || {
    echo "ERROR: Root home directory not found" >&2
    exit 1
}

TMUX_URL="https://raw.githubusercontent.com/anatolmales/linuxinstall/main/tmux.conf"
TMUX_SOURCE="${1:-$TMUX_URL}"
BASHRC="$ROOT_HOME/.bashrc"
TMUX_CONF="/etc/tmux.conf"
DATE="$(date +%F_%H-%M-%S_%N)"

case "$TMUX_SOURCE" in
    https://*) ;;
    *://*)
        echo "ERROR: Only HTTPS URLs are accepted" >&2
        exit 1
        ;;
    *)
        if [[ ! -s "$TMUX_SOURCE" ]]; then
            echo "ERROR: tmux.conf not found or empty: $TMUX_SOURCE" >&2
            exit 1
        fi
        ;;
esac

OS_NAME="Linux"
if [[ -f /etc/os-release ]]; then
    source /etc/os-release
    OS_NAME="${PRETTY_NAME:-Linux}"
fi

echo "=========================================="
echo "  Bash and tmux setup"
echo "  Server: $(hostname -f 2>/dev/null || hostname)"
echo "  OS: $OS_NAME"
echo "=========================================="

if command -v apt-get >/dev/null 2>&1; then
    PKG_MANAGER="apt"
elif command -v dnf >/dev/null 2>&1; then
    PKG_MANAGER="dnf"
elif command -v yum >/dev/null 2>&1; then
    PKG_MANAGER="yum"
else
    echo "ERROR: Unsupported package manager" >&2
    exit 1
fi

install_packages() {
    case "$PKG_MANAGER" in
        apt)
            apt-get update
            DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
            ;;
        dnf) dnf install -y "$@" ;;
        yum) yum install -y "$@" ;;
    esac
}

PACKAGES=()
if ! command -v tmux >/dev/null 2>&1; then
    PACKAGES+=(tmux)
fi
if [[ "$TMUX_SOURCE" == https://* ]] &&
   ! command -v wget >/dev/null 2>&1; then
    PACKAGES+=(wget)
fi
if ! command -v usermod >/dev/null 2>&1; then
    case "$PKG_MANAGER" in
        apt) PACKAGES+=(passwd) ;;
        *)   PACKAGES+=(shadow-utils) ;;
    esac
fi
if [[ -n "${PACKAGES[*]-}" ]]; then
    echo ">>> Installing packages: ${PACKAGES[*]}"
    install_packages "${PACKAGES[@]}"
fi

[[ -x /bin/bash ]] || {
    echo "ERROR: /bin/bash not found" >&2
    exit 1
}

WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT

echo ">>> Preparing tmux configuration"
case "$TMUX_SOURCE" in
    https://*)
        wget -q --timeout=15 --tries=3 -O "$WORK/tmux.conf" "$TMUX_SOURCE"
        ;;
    *)
        cp -- "$TMUX_SOURCE" "$WORK/tmux.conf"
        ;;
esac
test -s "$WORK/tmux.conf"

echo ">>> Preparing Bash configuration"

# Remove only the previous block managed by this installer.
# Abort if the markers are malformed instead of discarding user code.
if [[ -f "$BASHRC" ]]; then
    awk '
        /^# BEGIN MANAGED BASH CONFIG$/ {
            if (inside) exit 1
            inside=1
            next
        }
        /^# END MANAGED BASH CONFIG$/ {
            if (!inside) exit 1
            inside=0
            next
        }
        !inside { print }
        END { if (inside) exit 1 }
    ' "$BASHRC" > "$WORK/bashrc"
else
    : > "$WORK/bashrc"
fi

cat >> "$WORK/bashrc" <<'EOF'

# BEGIN MANAGED BASH CONFIG

if [[ $- == *i* ]]; then

    alias tm='tmux attach || tmux new'

    # Command history
    export HISTTIMEFORMAT="%d.%m.%Y %H:%M:%S "
    export HISTSIZE=50000
    export HISTFILESIZE=100000
    export HISTCONTROL=ignoreboth

    shopt -s histappend
    shopt -s checkwinsize

    # Bash 5.1+ supports an array of prompt commands.
    # Older Bash releases require a string.
    if [[ "${PROMPT_COMMAND[*]-}" != *"history -a"* ]]; then
        if (( BASH_VERSINFO[0] > 5 ||
              (BASH_VERSINFO[0] == 5 && BASH_VERSINFO[1] >= 1) )); then
            PROMPT_COMMAND=("${PROMPT_COMMAND[@]-}" 'history -a')
        else
            PROMPT_COMMAND="${PROMPT_COMMAND:+${PROMPT_COMMAND}$'\n'}history -a"
        fi
    fi

    # Identify the server role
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
            mail*)    HOST_COLOR=32 ;;
            mx*|pmg*) HOST_COLOR=33 ;;
            pve*)     HOST_COLOR=35 ;;
            pbs*)     HOST_COLOR=34 ;;
            *)        HOST_COLOR=36 ;;
        esac
    fi

    if (( EUID == 0 )); then
        USER_COLOR=31
    else
        USER_COLOR=32
    fi

    # Interactive prompt
    PS1='\[\e[1;'"${USER_COLOR}"'m\]\u'
    PS1+='\[\e[0m\]@'
    PS1+='\[\e[1;'"${HOST_COLOR}"'m\]${SERVER_FQDN}'
    PS1+='\[\e[0m\]:'
    PS1+='\[\e[1;33m\]\w'
    PS1+='\[\e[0m\]\$ '

fi

# END MANAGED BASH CONFIG
EOF

echo ">>> Validating Bash syntax"
bash -n "$WORK/bashrc"

echo ">>> Backing up configuration"
if [[ -f "$BASHRC" ]]; then
    cp -a -- "$BASHRC" "${BASHRC}.backup-${DATE}"
fi
if [[ -f "$TMUX_CONF" ]]; then
    cp -a -- "$TMUX_CONF" "${TMUX_CONF}.backup-${DATE}"
fi

echo ">>> Applying configuration"
if [[ -f "$BASHRC" ]]; then
    cat "$WORK/bashrc" > "$BASHRC"
else
    install -o root -g root -m 644 "$WORK/bashrc" "$BASHRC"
fi
install -o root -g root -m 644 "$WORK/tmux.conf" "$TMUX_CONF"

CURRENT_SHELL="$(getent passwd root | cut -d: -f7)"
if [[ "$CURRENT_SHELL" != /bin/bash ]]; then
    usermod -s /bin/bash root
    echo ">>> Default root shell: $CURRENT_SHELL -> /bin/bash"
else
    echo ">>> Bash is already the default root shell"
fi

if tmux list-sessions >/dev/null 2>&1; then
    if tmux source-file "$TMUX_CONF"; then
        echo ">>> tmux configuration reloaded"
    else
        echo "WARNING: tmux configuration could not be reloaded" >&2
    fi
fi

echo
echo "=========================================="
echo "  Setup completed"
echo "  Shell: $(getent passwd root | cut -d: -f7)"
echo "  Bash:  $BASH_VERSION"
echo "  Tmux:  $(tmux -V)"
echo "=========================================="
echo "Reconnect via SSH or run as root:"
echo "exec env SHELL=/bin/bash /bin/bash"
