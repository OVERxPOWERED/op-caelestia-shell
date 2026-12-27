#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
ROOT="$(pwd -P)"

# Look for local build or system QML plugins. M3Shapes is packaged separately (qt6-m3shapes-git),
# so locate Caelestia and M3Shapes independently instead of requiring both in the same prefix.
QML_PATHS=()
candidates=(
    "$ROOT/build/qml"
    "$ROOT/.local-caelestia-plugin/lib/qt6/qml"
    "$ROOT/.local-caelestia-plugin/usr/lib/qt6/qml"
    "$ROOT/.local-caelestia-plugin/usr/local/lib/qt6/qml"
    "$ROOT/.local-caelestia-plugin/usr/usr/lib/qt6/qml"
    "/usr/lib/qt6/qml"
    "/usr/local/lib/qt6/qml"
)

found_caelestia=""
for candidate in "${candidates[@]}"; do
    if [[ -d "$candidate/Caelestia" ]]; then
        found_caelestia="$candidate"
        QML_PATHS+=("$candidate")
        break
    fi
done

for candidate in "${candidates[@]}"; do
    if [[ -d "$candidate/M3Shapes" ]]; then
        if [[ "$candidate" != "$found_caelestia" ]]; then
            QML_PATHS+=("$candidate")
        fi
        break
    fi
done

if ((${#QML_PATHS[@]})); then
    QML_PREFIX="$(IFS=:; echo "${QML_PATHS[*]}")"
    export QML_IMPORT_PATH="$QML_PREFIX${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
    export QML2_IMPORT_PATH="$QML_PREFIX${QML2_IMPORT_PATH:+:$QML2_IMPORT_PATH}"
fi

if [[ -z "${CAELESTIA_LIB_DIR:-}" ]]; then
    for lib_candidate in \
        "$ROOT/build/lib" \
        "$ROOT/.local-caelestia-plugin/lib/caelestia" \
        "$ROOT/.local-caelestia-plugin/usr/lib/caelestia" \
        "$ROOT/.local-caelestia-plugin/usr/local/lib/caelestia" \
        "$ROOT/.local-caelestia-plugin/usr/usr/lib/caelestia"; do
        if [[ -x "$lib_candidate/version" ]]; then
            export CAELESTIA_LIB_DIR="$lib_candidate"
            break
        fi
    done
fi

# Quickshell does not take the icon theme from qt6ct, so without this file pickers, and any
# icon looked up by name, show missing-icon squares. Use the theme you already chose in qt6ct
# (or GTK), unless QS_ICON_THEME is set.
if [[ -z "${QS_ICON_THEME:-}" ]]; then
    theme=""
    qt6ct_conf="${XDG_CONFIG_HOME:-$HOME/.config}/qt6ct/qt6ct.conf"
    if [[ -r "$qt6ct_conf" ]]; then
        theme="$(sed -n 's/^icon_theme=//p' "$qt6ct_conf" 2>/dev/null | head -n1 || true)"
    fi
    if [[ -z "$theme" ]] && command -v gsettings >/dev/null 2>&1; then
        theme="$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'" || true)"
    fi
    [[ -n "$theme" ]] && export QS_ICON_THEME="$theme"
fi

exec quickshell -p "$ROOT/shell.qml" "$@"
