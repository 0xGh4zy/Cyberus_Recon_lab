#!/bin/bash
# install-tools.sh — install everything needed for the Cyberus recon session (Kali / Debian)
# Usage: ./install-tools.sh

# command:package (only missing ones get installed)
TOOLS="docker:docker.io unzip:unzip curl:curl jq:jq dirsearch:dirsearch ffuf:ffuf subfinder:subfinder assetfinder:assetfinder httpx-toolkit:httpx-toolkit"
LOG="/tmp/cyberus-install.log"

gold="\033[1;33m"; red="\033[1;31m"; green="\033[1;32m"; reset="\033[0m"
info() { echo -e "${gold}[*]${reset} $1"; }
ok()   { echo -e "${green}[+]${reset} $1"; }
warn() { echo -e "${red}[!]${reset} $1"; }

# ---- intro: the "you are hacked" screen (only in a real terminal) ----
intro() {
    local cols lines g="\033[1;32m" r="\033[1;31m" blink="\033[5m"
    cols=$(tput cols 2>/dev/null || echo 80)
    lines=$(tput lines 2>/dev/null || echo 24)
    tput civis 2>/dev/null   # hide cursor
    clear

    # matrix rain
    for i in $(seq 1 $((lines * 2))); do
        echo -e "${g}$(LC_ALL=C tr -dc 'A-Za-z0-9@#$%&*<>/\\|' </dev/urandom | head -c "$cols")${reset}"
        sleep 0.02
    done

    local banner
    banner=$(cat <<'EOF'
__   _____  _   _      _    ____  _____
\ \ / / _ \| | | |    / \  |  _ \| ____|
 \ V / | | | | | |   / _ \ | |_) |  _|
  | || |_| | |_| |  / ___ \|  _ <| |___
  |_| \___/ \___/  /_/   \_\_| \_\_____|

 _   _    _    ____ _  _______ ____     _  __
| | | |  / \  / ___| |/ / ____|  _ \   (_) \ \
| |_| | / _ \| |   | ' /|  _| | | | |      | |
|  _  |/ ___ \ |___| . \| |___| |_| |   _  | |
|_| |_/_/   \_\____|_|\_\_____|____/   ( ) | |
                                       |/ /_/
EOF
)
    local width=47 height=12
    local left=$(( (cols - width) / 2 )); [ $left -lt 0 ] && left=0
    local top=$(( (lines - height - 4) / 2 )); [ $top -lt 0 ] && top=0
    local pad; pad=$(printf '%*s' "$left" '')

    draw() {
        clear
        for _ in $(seq 1 $top); do echo; done
        while IFS= read -r line; do printf '%b%s%b\n' "$1" "${pad}${line}" "$reset"; done <<< "$banner"
    }

    # glitch: flash a few times
    for c in "$r" "$g" "$r" "$g" "$r"; do draw "$c"; sleep 0.15; done

    echo
    local msg="Press ENTER to continue..."
    printf '%*s' $(( (cols - ${#msg}) / 2 )) ''
    echo -e "${blink}${gold}${msg}${reset}"
    tput cnorm 2>/dev/null   # show cursor
    read -r
    clear
    echo -e "${green}Just kidding ;) Let's install your hacking tools.${reset}"
    echo
}

[ -t 0 ] && [ -t 1 ] && intro

echo -e "${gold}Cyberus Recon Session · tools installer · 0xgh4zy${reset}"
echo

command -v apt >/dev/null 2>&1 || { warn "This script needs apt (Kali, Ubuntu or Debian)."; exit 1; }
[ "$(id -u)" -eq 0 ] && warn "Run this as your normal user, not root (it will ask for sudo when needed)."

# ---- 1. install only the missing tools, with a progress bar ----
sudo -v || { warn "sudo is needed to install tools."; exit 1; }   # ask for the password once, up front

MISSING_PKGS=()
for t in $TOOLS; do
    command -v "${t%%:*}" >/dev/null 2>&1 || MISSING_PKGS+=("${t##*:}")
done

bar() {   # bar <done> <total> <label>
    local done=$1 total=$2 w=30
    local fill=$(( done * w / total ))
    printf "\r   ${gold}[%s%s]${reset} %d/%d  %-28s" \
        "$(printf '#%.0s' $(seq 1 $fill) 2>/dev/null | head -c $fill)" \
        "$(printf -- '-%.0s' $(seq 1 $((w - fill))) 2>/dev/null | head -c $((w - fill)))" \
        "$done" "$total" "$3"
}

spin_while() {   # spin_while <pid> <done> <total> <label>
    local s='|/-\' i=0
    while kill -0 "$1" 2>/dev/null; do
        bar "$2" "$3" "${s:i++%4:1} $4"
        sleep 0.15
    done
    wait "$1"
}

apt_install() {   # install one package quietly, in the background
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$1" >>"$LOG" 2>&1 &
    spin_while $! "$2" "$3" "$1"
}

if [ ${#MISSING_PKGS[@]} -eq 0 ]; then
    ok "All tools are already installed"
else
    total=${#MISSING_PKGS[@]}
    info "Installing $total tool(s): ${MISSING_PKGS[*]}"
    : > "$LOG"
    UPDATED=0
    FAILED=()
    for i in "${!MISSING_PKGS[@]}"; do
        pkg=${MISSING_PKGS[$i]}
        if ! apt_install "$pkg" "$i" "$total"; then
            # package lists may be old: update once, then try again
            if [ "$UPDATED" -eq 0 ]; then
                sudo apt-get update -qq >>"$LOG" 2>&1 &
                spin_while $! "$i" "$total" "updating package lists"
                UPDATED=1
                apt_install "$pkg" "$i" "$total" || FAILED+=("$pkg")
            else
                FAILED+=("$pkg")
            fi
        fi
    done
    bar "$total" "$total" "done"
    echo
    [ ${#FAILED[@]} -gt 0 ] && warn "Failed: ${FAILED[*]} (details in $LOG)"
fi

# ---- 2. start Docker now and on every boot ----
info "Starting Docker..."
sudo systemctl enable --now docker

# ---- 3. let this user run docker without sudo ----
if id -nG "$USER" | grep -qw docker; then
    ok "User '$USER' is already in the docker group"
    NEED_RELOGIN=0
else
    sudo usermod -aG docker "$USER"
    ok "Added '$USER' to the docker group"
    NEED_RELOGIN=1
fi

# ---- 4. download the lab's base image now, so the lab starts fast later ----
info "Downloading the lab base image (about 20 MB)..."
sudo docker pull -q python:3.12-alpine >/dev/null && ok "Base image ready" || warn "Couldn't download the base image (the lab will try again when it starts)."

# ---- 5. check everything ----
echo
info "Checking tools:"
MISSING=0
for t in $TOOLS; do
    cmd=${t%%:*}
    if command -v "$cmd" >/dev/null 2>&1; then
        echo -e "   ${green}✓${reset} $cmd"
    else
        echo -e "   ${red}✗${reset} $cmd"
        MISSING=1
    fi
done
echo

[ "$MISSING" -eq 1 ] && warn "Some tools are missing. Run the script again, or install them by hand." || ok "All tools installed!"

echo
echo -e "   ${gold}Don't forget:${reset} install the ${gold}Wappalyzer${reset} extension in Firefox."
if [ "$NEED_RELOGIN" -eq 1 ]; then
    echo -e "   ${gold}Log out and log back in${reset} (or reboot) so you can use docker without sudo."
fi
echo
