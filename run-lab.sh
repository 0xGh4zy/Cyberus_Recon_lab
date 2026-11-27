#!/bin/bash
# run-lab.sh — unzip the Cyberus Recon Lab and start it
# Usage: ./run-lab.sh [path/to/cyberus-lab.zip]

ZIP="${1:-cyberus-lab.zip}"
DIR="cyberus-lab"
NAME="cyberus-lab"
# ports to try, in order (8080 is last because Burp Suite uses it)
PORTS="1337 8888 9090 8081 8080"

gold="\033[1;33m"; red="\033[1;31m"; green="\033[1;32m"; reset="\033[0m"
info() { echo -e "${gold}[*]${reset} $1"; }
ok()   { echo -e "${green}[+]${reset} $1"; }
fail() { echo -e "${red}[!]${reset} $1"; exit 1; }

echo -e "${gold}"
echo "   ____ __   __ ____  _____ ____  _   _ ____  "
echo "  / ___|\ \ / /| __ )| ____|  _ \| | | / ___| "
echo " | |     \ V / |  _ \|  _| | |_) | | | \___ \ "
echo " | |___   | |  | |_) | |___|  _ <| |_| |___) |"
echo "  \____|  |_|  |____/|_____|_| \_\\\\___/|____/ "
echo -e "            Recon Lab · 0xgh4zy${reset}"
echo

# ---- 1. check requirements ----
command -v unzip  >/dev/null 2>&1 || fail "unzip is not installed. Run: sudo apt install unzip"
command -v docker >/dev/null 2>&1 || fail "Docker is not installed. Run: sudo apt install docker.io"

# use sudo for docker if the current user can't talk to the daemon
DOCKER="docker"
if ! docker info >/dev/null 2>&1; then
    if sudo docker info >/dev/null 2>&1; then
        DOCKER="sudo docker"
    else
        fail "Docker is installed but not running. Run: sudo systemctl start docker"
    fi
fi
ok "Requirements OK"

# ---- 2. unzip ----
if [ -d "$DIR" ]; then
    info "Folder '$DIR' already exists, using it (delete it to unzip again)"
else
    [ -f "$ZIP" ] || fail "Can't find '$ZIP'. Put it next to this script or pass its path: ./run-lab.sh path/to/cyberus-lab.zip"
    info "Unzipping $ZIP..."
    unzip -q "$ZIP" || fail "Unzip failed"
    ok "Unzipped to ./$DIR"
fi
cd "$DIR" || fail "Can't enter '$DIR'"

# ---- 3. build ----
info "Building the lab (first time can take a minute)..."
$DOCKER build -q -t "$NAME" . >/dev/null || fail "Docker build failed"
ok "Image built"

# remove an old copy of the lab so its port is free again
$DOCKER rm -f "$NAME" >/dev/null 2>&1

# ---- 4. run on the first free port ----
port_busy() { (echo > /dev/tcp/127.0.0.1/"$1") >/dev/null 2>&1; }

PORT=""
for p in $PORTS; do
    if port_busy "$p"; then
        info "Port $p is busy, trying another..."
        continue
    fi
    if $DOCKER run -d --name "$NAME" -p "$p:80" --restart unless-stopped "$NAME" >/dev/null 2>&1; then
        PORT="$p"
        break
    fi
    $DOCKER rm -f "$NAME" >/dev/null 2>&1
done
[ -n "$PORT" ] || fail "No free port found (tried: $PORTS). Close some programs and run again."

URL="http://localhost:$PORT"

# ---- 5. wait until it answers ----
info "Waiting for the lab to come up..."
for i in $(seq 1 30); do
    if curl -s -o /dev/null "$URL" 2>/dev/null; then
        echo
        ok "Lab is running!"
        echo
        echo -e "   Target:      ${gold}$URL${reset}"
        echo -e "   Challenges:  ${gold}$URL/challenges${reset}"
        echo
        echo "   Stop it:     $DOCKER rm -f $NAME"
        echo
        command -v xdg-open >/dev/null 2>&1 && xdg-open "$URL" >/dev/null 2>&1 &
        exit 0
    fi
    sleep 1
done

fail "The lab didn't answer on $URL. Check the logs: $DOCKER logs $NAME"
