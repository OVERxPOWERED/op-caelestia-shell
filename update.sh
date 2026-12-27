#!/usr/bin/env bash
# Update OP-Caelestia Shell from origin, rebuild, and restart the running shell.
#
#   ./update.sh              pull origin, rebuild (package if installed, else local plugin), and restart
#   ./update.sh --local      pull origin, rebuild local .local-caelestia-plugin, and restart local shell
#   ./update.sh --package    pull origin, rebuild/reinstall the pacman package, and restart op-caelestia
#   ./update.sh --no-pull    skip git pull and only rebuild/restart from the current checkout
#   -y, --yes                pass --noconfirm when reinstalling the pacman package
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$ROOT"

MODE="auto"
PULL=true
YES=false

for arg in "$@"; do
    case "$arg" in
        --local) MODE="local" ;;
        --package) MODE="package" ;;
        --no-pull) PULL=false ;;
        -y|--yes) YES=true ;;
        -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
    esac
done

if [[ -t 1 ]]; then B=$'\033[1m' G=$'\033[32m' Y=$'\033[33m' R=$'\033[31m' N=$'\033[0m'; else B="" G="" Y="" R="" N=""; fi
info() { echo "${B}==>${N} $*"; }
warn() { echo "${Y}warn${N} $*" >&2; }
die()  { echo "${R}error${N} $*" >&2; exit 1; }

installed_pkg() { pacman -Qq op-caelestia-shell 2>/dev/null || pacman -Qq op-caelestia-shell-git 2>/dev/null || true; }

pkg="$(installed_pkg)"
if [[ "$MODE" == "auto" ]]; then
    if [[ -n "$pkg" ]]; then
        MODE="package"
    else
        MODE="local"
    fi
elif [[ "$MODE" == "package" && -z "$pkg" ]]; then
    pkg="op-caelestia-shell-git"
fi

# ---------------------------------------------------------------- git update
if $PULL; then
    command -v git >/dev/null || die "git is required"
    git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "$ROOT is not a git repository"

    branch="$(git -C "$ROOT" symbolic-ref --quiet --short HEAD || true)"
    [[ -n "$branch" ]] || die "Detached HEAD; check out a branch (e.g. main) or pass --no-pull."

    upstream_ref="$(git -C "$ROOT" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
    if [[ -z "$upstream_ref" ]]; then
        upstream_ref="origin/$branch"
    fi
    remote="${upstream_ref%%/*}"
    remote_branch="${upstream_ref#*/}"

    info "Fetching latest changes from $remote/$remote_branch..."
    git -C "$ROOT" fetch "$remote" "$remote_branch"

    local_rev="$(git -C "$ROOT" rev-parse HEAD)"
    remote_rev="$(git -C "$ROOT" rev-parse "$upstream_ref")"

    if [[ "$local_rev" == "$remote_rev" ]]; then
        info "Already up to date with $upstream_ref."
    else
        stashed=false
        if [[ -n "$(git -C "$ROOT" status --porcelain)" ]]; then
            info "Stashing uncommitted local changes..."
            git -C "$ROOT" stash push -u -m "Auto-stash before update.sh"
            stashed=true
        fi

        if ! git -C "$ROOT" merge --ff-only "$upstream_ref"; then
            if $stashed; then
                git -C "$ROOT" stash pop || warn "Could not automatically restore stash; run 'git stash pop' manually."
            fi
            die "Branch '$branch' has diverged from $upstream_ref. Reconcile manually (see docs/upstream-sync-roadmap.md if syncing upstream) or run with --no-pull."
        fi

        if $stashed; then
            info "Restoring uncommitted local changes..."
            git -C "$ROOT" stash pop || die "Restored changes conflicted with updated files; resolve conflicts and re-run with --no-pull."
        fi
    fi
fi

# ---------------------------------------------------------------- build & restart
if [[ "$MODE" == "package" ]]; then
    pkg_dir="$ROOT/dist/arch/$pkg"
    [[ -d "$pkg_dir" ]] || die "Package directory not found: $pkg_dir"

    info "Building and installing $pkg..."
    makeflags=(-si --needed)
    $YES && makeflags+=(--noconfirm)
    (cd "$pkg_dir" && makepkg "${makeflags[@]}")

    qs_list="$(quickshell -p /usr/share/op-caelestia/shell.qml list -j 2>/dev/null || true)"
    if [[ "$qs_list" =~ \"pid\":[[:space:]]*[0-9] ]]; then
        info "Restarting op-caelestia..."
        if [[ -x /usr/bin/op-caelestia ]]; then
            /usr/bin/op-caelestia --restart
        else
            op-caelestia --restart
        fi
    else
        info "Done. Start the shell with: op-caelestia"
    fi
else
    for cmd in cmake ninja; do
        command -v "$cmd" >/dev/null || die "$cmd is required to build the local plugin (sudo pacman -S --needed cmake ninja)."
    done
    info "Building local C++ plugin..."
    cmake -S "$ROOT" -B "$ROOT/build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/
    cmake --build "$ROOT/build"
    DESTDIR="$ROOT/.local-caelestia-plugin" cmake --install "$ROOT/build"

    info "Restarting local OP-Caelestia Shell..."
    setsid -f "$ROOT/scripts/startup-shell.sh" --restart >/dev/null 2>&1
fi

echo "${G}ok${N}  Update complete."
