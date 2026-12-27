<h1 align="center">OP-Caelestia Shell</h1>

<p align="center">
  <strong>A desktop shell for Hyprland, built on Quickshell. A fork of Caelestia with a settings app, display management, clipboard &amp; emoji picker, voice typing, and a health checker.</strong>
</p>

<div align="center">

[![GitHub last commit](https://img.shields.io/github/last-commit/OVERxPOWERED/op-caelestia-shell?style=for-the-badge&labelColor=0f141c&color=80caff)](https://github.com/OVERxPOWERED/op-caelestia-shell/commits/main)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue?style=for-the-badge&labelColor=0f141c&color=38bdf8)](LICENSE)
[![Framework: Quickshell](https://img.shields.io/badge/Framework-Quickshell-ff79c6?style=for-the-badge&labelColor=0f141c&color=f472b6)](https://quickshell.org)
[![Compositor: Hyprland](https://img.shields.io/badge/Compositor-Hyprland-00c853?style=for-the-badge&labelColor=0f141c&color=4ade80)](https://hyprland.org)

</div>


https://github.com/user-attachments/assets/4533cefc-03f9-40ca-8f49-ae0697721ba5

---

## What this is

OP-Caelestia Shell is a fork of [caelestia-dots/shell](https://github.com/caelestia-dots/shell). It keeps Caelestia's look (fluid
shapes, Material You colours) and adds things built for daily use on a laptop: a full settings app, proper display handling,
a native clipboard &amp; emoji picker, live voice typing, a frosted lock screen, a place to see what is broken, and more.

> **Status: beta.** It is developed and tested on one machine (Arch, Hyprland 0.56, Intel graphics, one laptop panel plus an
> occasional external display). It works there; expect rough edges elsewhere, and please report them.

## What it adds

- **Nexus**, a settings app with search for every individual setting. [Details](docs/nexus.md)
- **Display management**: plug-in chooser (extend, mirror, display only, laptop only), saved layouts, mirroring that matches the laptop's shape, per-display interface size, confirm-or-revert for risky changes.
- **Doctor**: health checks for Wi-Fi, Bluetooth, audio, portals, helpers, crashes, plugin builds and disk space, safe one-click fixes, and an optional background watchdog.
- **Look &amp; feel**: window spacing presets, overview blur, window opacity, animation speed, SDF glass bevel rims, and app fonts (including your own font files). Everything is opt-in.
- **Workspace overview** with a carousel and a grid, drag to reorder workspaces and move windows, plus multi-monitor workspace distribution strategies.
- **Native clipboard &amp; emoji picker**: searchable `cliphist` history with pinned entries, image thumbnails and inspector, plus an integrated emoji &amp; symbol tab.
- **Live voice typing**: optional local dictation pill (`whisper.cpp` + Silero VAD + `wtype`) with Classic, Compact, and Dynamic Wave themes and spoken punctuation/undo.
- **Frosted lock screen**: configurable glass card layouts and design styles, optional 3x3 pattern unlock, fingerprint (`fprintd`), and face unlock (`Howdy`).
- **Dock**, **quick notes**, **per-app audio**, **per-app notification controls**, Google Calendar sync, and the **Nebula** theme (plus custom themes in `~/.local/share/op-caelestia/themes/`). [Details](docs/features.md)

## Requirements

- An **Arch-based** system (Arch, CachyOS, EndeavourOS) with **Hyprland**. Other distributions and compositors are not supported.
- **Hyprland 0.55 or newer with a `hyprland.lua` config** for the Display and Look &amp; feel features. On the older `hyprland.conf` the shell runs, but those live Hyprland overrides do nothing.
- `quickshell` (0.3 or newer, from Arch `extra`), `caelestia-cli` (AUR), `cliphist`, `wl-clipboard`, `python-pillow`, plus the packages listed in [docs/installation.md](docs/installation.md).

## Install

```bash
git clone https://github.com/OVERxPOWERED/op-caelestia-shell.git
cd op-caelestia-shell
./install.sh
```

The installer builds and installs the shell as a real `pacman` package (`op-caelestia-shell-git`), installs missing dependencies (asking first), adds the `op-caelestia` command, and offers to set up Hyprland autostart and suggested keybinds (with a backup and one-command undo via `op-caelestia config restore`). It runs side by side with vanilla Caelestia without touching it.

Common installer flags:

```bash
./install.sh --dry-run     # preview every step without changing anything
./install.sh --keybinds    # install and add suggested Hyprland keybinds
./install.sh --no-hyprland # skip Hyprland setup
./install.sh --uninstall   # undo Hyprland setup and remove the package
```

Full instructions, manual local builds, updating (`./update.sh`), and troubleshooting are in [docs/installation.md](docs/installation.md).

## Usage

```bash
op-caelestia               # start the shell
op-caelestia -r            # restart the shell
op-caelestia -k            # stop the shell
op-caelestia -l            # stream live logs
op-caelestia -v            # print package and Quickshell versions
op-caelestia ipc show      # list available IPC targets and functions
op-caelestia config status # inspect Hyprland integration status
```

If you skipped keybinds during install, bind keys to the shell's shortcuts in Hyprland; see [docs/keybindings.md](docs/keybindings.md).

## Documentation

| | |
| --- | --- |
| [Installation](docs/installation.md) | Packages, building, autostart, updating, troubleshooting |
| [Keybindings](docs/keybindings.md) | Every shortcut the shell offers, and the command line |
| [Nexus](docs/nexus.md) | The settings app, page by page |
| [Features](docs/features.md) | Dock, overview, clipboard, voice typing, notes, lock screen, themes and more |
| [Configuration](docs/configuration.md) | Every `shell.json` option with its default (generated from the source) |

## Contributing

Issues and pull requests are welcome; see [.github/CONTRIBUTING.md](.github/CONTRIBUTING.md). If a problem also happens in vanilla
Caelestia, report it to [caelestia-dots/shell](https://github.com/caelestia-dots/shell).

## Credits

- [caelestia-dots/shell](https://github.com/caelestia-dots/shell): the shell this is forked from, and the CLI it depends on.
- [Quickshell](https://quickshell.org) by outfoxxed: the toolkit it is built on.
- [Hyprland](https://hyprland.org): the compositor.
- [hyprmoncfg](https://github.com/crmne/hyprmoncfg): the display-profile engine behind saved layouts.

## License

[GNU General Public License v3.0](LICENSE), the same as upstream.
