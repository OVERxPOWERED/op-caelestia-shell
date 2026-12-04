#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
SHELL_QML="$ROOT/shell.qml"

# Ask this shell instance to exit so it can stop its helper processes (e.g. the
# Bluetooth agent) without touching vanilla Caelestia or other Quickshell shells.
stop_shell() {
    quickshell -p "$SHELL_QML" kill 2>/dev/null || return 0
    for _ in $(seq 30); do
        quickshell -p "$SHELL_QML" list >/dev/null 2>&1 || return 0
        sleep 0.1
    done
    sleep 0.2
}

case "${1:-}" in
    -k|--kill)
        echo "Stopping OP-Caelestia Shell..."
        stop_shell
        exit 0
        ;;
    -r|--restart)
        echo "Restarting OP-Caelestia Shell..."
        stop_shell
        shift || true
        exec "$SCRIPT_DIR/run-local-shell.sh" "$@"
        ;;
    -l|--log)
        exec quickshell -p "$SHELL_QML" log
        ;;
    ipc)
        shift
        exec quickshell -p "$SHELL_QML" ipc "$@"
        ;;
esac

touch /tmp/caelestia_boot_lock
exec "$SCRIPT_DIR/run-local-shell.sh" "$@"
