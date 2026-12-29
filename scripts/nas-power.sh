#!/bin/bash

set -euo pipefail

dsm_reachable() {
curl -ks --max-time 5 \
    "https://$NAS_IP:5001" -o /dev/null
}

nas_reachable() {
ping -c 1 -W 1 "$NAS_IP" > /dev/null 2>&1 ||
    dsm_reachable ||
    timeout 3 bash -c 'exec 3<>/dev/tcp/$1/22' _ "$NAS_IP" \
    > /dev/null 2>&1
}

nas_ssh() {
ssh -T \
    -i "$HOME/.ssh/nas_power" \
    -o IdentitiesOnly=yes \
    -o BatchMode=yes \
    -o StrictHostKeyChecking=yes \
    -o ConnectTimeout=10 \
    -o ServerAliveInterval=5 \
    -o ServerAliveCountMax=3 \
    "$NAS_USER@$NAS_IP" "$@"
}

echo "========================================"
echo "          NAS POWER MANAGEMENT"
echo "========================================"
echo ""
echo "NAS IP: $NAS_IP"
echo "Action: $NAS_ACTION"
echo ""

case "$NAS_ACTION" in

Start)
    if dsm_reachable; then
    echo "[OK] NAS is already online."
    exit 0
    fi

    : "${NAS_MAC:?NAS_MAC is not configured}"

    echo "[INFO] Sending Wake-on-LAN packet..."
    wakeonlan -i "$NAS_BROADCAST" "$NAS_MAC"

    echo "[INFO] Waiting for DSM to start..."
    echo ""

    for i in {1..30}; do
    if dsm_reachable; then
        echo ""
        echo "[SUCCESS] NAS is online."
        exit 0
    fi

    echo "[WAIT] Startup check $i/30"
    sleep 5
    done

    echo ""
    echo "[ERROR] NAS did not become reachable."
    exit 1
    ;;

Shutdown)
    echo "[INFO] Checking SSH authentication..."
    nas_ssh check

    echo ""
    echo "[INFO] Initiating graceful shutdown..."

    if nas_ssh shutdown; then
    echo "[OK] Shutdown command completed."
    else
    result=$?

    if [ "$result" -ne 255 ]; then
        echo "[ERROR] Shutdown command failed."
        exit "$result"
    fi

    echo "[INFO] SSH connection disconnected."
    fi

    echo ""
    echo "[INFO] Waiting for NAS to go offline..."

    for i in {1..30}; do
    if ! nas_reachable; then
        echo ""
        echo "[SUCCESS] NAS is no longer reachable."
        exit 0
    fi

    echo "[WAIT] Shutdown check $i/30"
    sleep 5
    done

    echo ""
    echo "[ERROR] NAS is still reachable."
    exit 1
    ;;

Status)
    if dsm_reachable; then
    echo "[ONLINE] NAS is running."
    echo "[ONLINE] DSM is reachable."
    elif nas_reachable; then
    echo "[WARNING] NAS is reachable."
    echo "[WARNING] DSM is unavailable."
    else
    echo "[OFFLINE] NAS is unreachable."
    fi
    ;;

*)
    echo "[ERROR] Invalid action."
    exit 1
    ;;

esac

echo ""
echo "========================================"