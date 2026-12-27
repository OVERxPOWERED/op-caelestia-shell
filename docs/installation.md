# Installation

OP-Caelestia Shell is a [Quickshell](https://quickshell.org) configuration plus a compiled C++ plugin. It is meant for
**Arch-based systems (Arch, CachyOS, EndeavourOS) running Hyprland**.

> **Status: beta.** It is developed and tested on one machine (Arch, Hyprland 0.56, Intel graphics).

## What you need

| Needed for | Packages |
| --- | --- |
| The shell itself | `quickshell` (0.3 or newer, Arch `extra`; `quickshell-git` also works), `hyprland` |
| Building the plugin | `base-devel`, `cmake`, `ninja`, `qt6-base`, `qt6-declarative`, `qt6-svg`, `qt6-imageformats`, `qt6-5compat`, `qt6-multimedia`, `qt6-shadertools`, `qt6-m3shapes-git` (AUR) |
| Audio, media, system info | `pipewire`, `libpipewire`, `pipewire-pulse`, `wireplumber`, `libcava` (AUR), `aubio`, `libqalculate`, `lm_sensors`, `power-profiles-daemon` |
| Network, Bluetooth, displays | `networkmanager`, `bluez`, `bluez-utils`, `python-dbus`, `python-gobject`, `brightnessctl`, `ddcutil`, `iw` |
| Wallpapers, colour schemes, screen recording | `caelestia-cli` (AUR). The shell calls it for `caelestia wallpaper`, `caelestia scheme` and `caelestia record` |
| Clipboard, emoji picker, keyboard layout and screenshots | `cliphist`, `wl-clipboard`, `python-pillow`, `swappy`, `slurp`, `grim`, `libxml2` |
| Fonts | `fontconfig`, `ttf-material-symbols-variable`, `ttf-rubik-vf` (AUR), `ttf-cascadia-code-nerd` |
| Optional | `xdg-desktop-portal-hyprland` (screen share / file pickers), `hyprmoncfg` (AUR, saved display layouts in Nexus > Display), `hyprsunset` (blue light filter), `wtype` (voice typing text injection), `polkit-gnome`, `fprintd` (fingerprint), `python-pymupdf` (PDFs in AI chat), `howdy` (face unlock) |

## Hyprland version

The Display and Look & feel (Density, Glass, Motion) features change Hyprland **live** through its Lua configuration API, which needs
**Hyprland 0.55 or newer using a `hyprland.lua` config**. On the older `hyprland.conf` format the shell still runs, but those
features do nothing. Hyprland has deprecated the old format and plans to drop it, so this is where things are heading.

## Install with the script (recommended)

```bash
git clone https://github.com/OVERxPOWERED/op-caelestia-shell.git
cd op-caelestia-shell
./install.sh
```

What `./install.sh` does (asking before every step):

1. Checks your Arch system, `base-devel` build tools, `curl`, and disk space.
2. Installs the required AUR packages (`caelestia-cli`, `libcava`, `ttf-rubik-vf`, `qt6-m3shapes-git`) using `paru` or `yay` (or builds `paru-bin` if you have neither).
3. Builds and installs the shell as a real `pacman` package (`op-caelestia-shell-git`) into `/usr/share/op-caelestia`, `/usr/lib/op-caelestia`, and `/usr/bin/op-caelestia`.
4. Offers to install recommended official extras (`xdg-desktop-portal-hyprland`, `polkit-gnome`, `power-profiles-daemon`, `hyprsunset`, `iw`) if missing.
5. Offers to configure Hyprland autostart and suggested keybinds using `op-caelestia config apply` (writes `~/.config/hypr/op-caelestia.{lua,conf}` and adds one marked include block to your main config, with a backup and `op-caelestia config restore` to undo).
6. Verifies the installed package, QML plugin modules, and dependency checks (the same dependency checks are always available in **Nexus > Doctor**).

Useful flags:

- `./install.sh --dry-run` — preview everything without changing your system
- `./install.sh -y` / `--yes` — non-interactive install
- `./install.sh --keybinds` — include suggested keybinds in Hyprland setup
- `./install.sh --no-hyprland` — leave your Hyprland config untouched
- `./install.sh --release` — build the tagged release `PKGBUILD` (`op-caelestia-shell`)
- `./install.sh --uninstall` — undo the Hyprland setup and remove the package (keeps `~/.config/caelestia` and your notes)

It runs side by side with vanilla Caelestia without touching it.

## Install as a package manually

If you prefer to handle AUR dependencies and `makepkg` yourself:

```bash
paru -S --needed caelestia-cli libcava ttf-rubik-vf qt6-m3shapes-git
git clone https://github.com/OVERxPOWERED/op-caelestia-shell.git
cd op-caelestia-shell/dist/arch/op-caelestia-shell-git
makepkg -si
```

Then start it with `op-caelestia`, and optionally set up Hyprland with `op-caelestia config apply --keybinds`.

## Run from a local checkout (for development)

If you want to hack on QML/C++ directly from a git checkout instead of installing to `/usr`:

```bash
# 1. Install official repo and AUR dependencies
sudo pacman -S --needed base-devel hyprland quickshell cmake ninja qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-5compat qt6-multimedia qt6-shadertools \
    pipewire libpipewire pipewire-pulse wireplumber aubio libqalculate lm_sensors power-profiles-daemon networkmanager bluez bluez-utils \
    python-dbus python-gobject python-pillow brightnessctl ddcutil cliphist wl-clipboard swappy slurp grim libxml2 \
    fontconfig ttf-material-symbols-variable ttf-cascadia-code-nerd xdg-desktop-portal-hyprland polkit-gnome hyprsunset iw
paru -S --needed caelestia-cli libcava ttf-rubik-vf qt6-m3shapes-git

# 2. Clone the shell
git clone https://github.com/OVERxPOWERED/op-caelestia-shell.git ~/.config/quickshell/op-caelestia
cd ~/.config/quickshell/op-caelestia

# 3. Build the plugin into the folder (no root needed)
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/
cmake --build build
DESTDIR="$PWD/.local-caelestia-plugin" cmake --install build

# 4. Start it
./scripts/startup-shell.sh
```

## Optional: Voice typing backend

Voice typing uses `scripts/voice-type.py` together with:

- `wtype` (official `extra` repo) to type dictated text into the focused Wayland window.
- A Python environment with `numpy` and `sherpa-onnx` (either on system Python or in `~/.local/share/caelestia-voice-env/bin/python`) and the Silero VAD model at `~/.local/share/caelestia/models/silero_vad.onnx`.
- A local `whisper.cpp` HTTP server listening on `http://127.0.0.1:8089/inference` (and `/health`).

## Start it with Hyprland

For a packaged install, run:

```bash
op-caelestia config apply --keybinds
```

Or add it to your Hyprland config manually:

```lua
-- hyprland.lua
hl.on("hyprland.start", function() hl.exec_cmd("op-caelestia") end)
```

```ini
# hyprland.conf (old format)
exec-once = op-caelestia
```

If you are running from a local checkout instead of the package, replace `op-caelestia` with `~/.config/quickshell/op-caelestia/scripts/startup-shell.sh`.

Then check [keybindings.md](keybindings.md) for the full list of global shortcuts.

## Managing and updating the shell

Packaged install:

```bash
op-caelestia               # start (pass -d to detach, -n to avoid duplicates)
op-caelestia -r            # restart
op-caelestia -k            # stop
op-caelestia -l            # live log (forwards flags like -f or -t 100)
op-caelestia -v            # version info
op-caelestia ipc show      # list IPC targets and functions
op-caelestia config status # check Hyprland integration
```

Local checkout:

```bash
./scripts/startup-shell.sh        # start (pass -d to detach, -n to avoid duplicates)
./scripts/startup-shell.sh -r     # restart
./scripts/startup-shell.sh -k     # stop
./scripts/startup-shell.sh -l     # live log (forwards flags like -f or -t 100)
```

To update from the repository (pulls `origin`, rebuilds either the package or the local plugin, and restarts the shell):

```bash
./update.sh
```

## Troubleshooting

- **Squares instead of icons in file pickers:** `op-caelestia` and `run-local-shell.sh` set `QS_ICON_THEME` from your `qt6ct` (or GTK) icon theme when starting. If it is still wrong, set `QS_ICON_THEME=<theme name>` yourself.
- **A font you added shows as another font:** Qt reads the installed fonts once at startup. Restart the shell (Nexus > Look & feel offers a button).
- **Clipboard thumbnails or emojis do not appear:** make sure `cliphist`, `wl-clipboard`, `python-pillow`, and `caelestia-cli` are installed, and that `wl-paste --watch cliphist store` is running in your Hyprland session.
- **Something looks broken:** open Nexus > Doctor. It checks services, helpers, portals, crashes and more.
- **Crash:** reports are saved in `~/.cache/quickshell/crashes/`; attach `report.txt` and `log.qslog.log` to an issue.
