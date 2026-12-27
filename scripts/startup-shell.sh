#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd -P)"
SHELL_QML="$ROOT/shell.qml"

usage() {
    cat <<'EOF'
startup-shell.sh [option]

  (none)         start the local checkout shell (pass -d/-n to detach or avoid duplicates)
  -r, --restart  restart the local shell (forwards extra flags like -d/-n)
  -k, --kill     stop the local shell
  -l, --log      show the local shell's log (forwards flags like -f or -t 100)
  ipc <args>     run a Quickshell IPC command (e.g. `./scripts/startup-shell.sh ipc show`)
  -h, --help     this text
EOF
}

shell_pids() {
    quickshell -p "$SHELL_QML" list -j 2>/dev/null |
        sed -n 's/.*"pid":[[:space:]]*\([0-9][0-9]*\).*/\1/p' || true
}

# Ask this shell instance to exit so it can stop its helper processes (e.g. the
# Bluetooth agent) without touching vanilla Caelestia or other Quickshell shells.
stop_shell() {
    local pids pid
    pids="$(shell_pids)"
    [[ -n "$pids" ]] || return 0

    quickshell -p "$SHELL_QML" kill >/dev/null 2>&1 || true
    for _ in $(seq 30); do
        pids="$(shell_pids)"
        [[ -n "$pids" ]] || return 0
        sleep 0.1
    done

    for pid in $pids; do kill -TERM "$pid" 2>/dev/null || true; done
    for _ in $(seq 10); do
        pids="$(shell_pids)"
        [[ -n "$pids" ]] || return 0
        sleep 0.1
    done
    for pid in $pids; do kill -KILL "$pid" 2>/dev/null || true; done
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
        shift
        exec quickshell -p "$SHELL_QML" log "$@"
        ;;
    ipc)
        shift
        exec quickshell -p "$SHELL_QML" ipc "$@"
        ;;
    -h|--help)
        usage
        exit 0
        ;;
esac

touch /tmp/caelestia_boot_lock
exec "$SCRIPT_DIR/run-local-shell.sh" "$@"
