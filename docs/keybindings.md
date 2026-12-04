# Keybindings

The shell registers **global shortcuts** with Hyprland under the app id `caelestia`. They do nothing until you bind a key to them.

If you installed the package, `op-caelestia config apply --keybinds` can add the starter binds for you (never overriding keys you already bound). You can also bind any shortcut manually in your Hyprland config:

```lua
-- hyprland.lua
hl.bind("SUPER + Space", hl.dsp.global("caelestia:launcher"), { release = true })
hl.bind("SUPER + Tab",   hl.dsp.global("caelestia:overview"))
hl.bind("SUPER + I",     hl.dsp.global("caelestia:nexus"))
hl.bind("SUPER + V",     hl.dsp.global("caelestia:clipboard"))
```

```ini
# hyprland.conf (old format)
bindr = SUPER, Space, global, caelestia:launcher
bind  = SUPER, Tab,   global, caelestia:overview
bind  = SUPER, I,     global, caelestia:nexus
bind  = SUPER, V,     global, caelestia:clipboard
```

The key choices above are only examples; use whatever suits you.

## Shortcuts

| Name | What it does |
| --- | --- |
| `caelestia:launcher` | Open or close the app launcher |
| `caelestia:launcherInterrupt` | Interrupt the launcher keybind (for a launcher bound to a lone modifier key, so combos like Super+key do not open it) |
| `caelestia:overview` | Open or close the workspace overview |
| `caelestia:showall` | Toggle launcher, dashboard and OSD together |
| `caelestia:nexus` | Open or close Nexus, the settings app |
| `caelestia:clipboard` | Open or close the clipboard history manager |
| `caelestia:emojis` | Open or close the emoji &amp; symbol picker |
| `caelestia:voicetype` | Start or finish live voice typing |
| `caelestia:dashboard` | Toggle the dashboard |
| `caelestia:sidebar` | Toggle the sidebar (notifications) |
| `caelestia:utilities` | Toggle utilities (quick toggles) |
| `caelestia:session` | Toggle the session (power) menu |
| `caelestia:lock` | Lock the screen |
| `caelestia:clearNotifs` | Dismiss all notifications |
| `caelestia:brightnessUp`, `caelestia:brightnessDown` | Screen brightness |
| `caelestia:mediaToggle`, `caelestia:mediaNext`, `caelestia:mediaPrev`, `caelestia:mediaStop` | Media keys |
| `caelestia:screenshot`, `caelestia:screenshotFreeze`, `caelestia:screenshotClip`, `caelestia:screenshotFreezeClip` | Open the screenshot tool (also in freeze mode, and to the clipboard) |
| `caelestia:refreshDevices` | Reload devices |

## Command line

Everything the shell exposes can also be called from a terminal through Quickshell's IPC.

For a packaged install (`op-caelestia`):

```bash
op-caelestia ipc show                      # list all targets and functions
op-caelestia ipc call nexus open           # open Nexus
op-caelestia ipc call clipboard toggle     # toggle clipboard manager
op-caelestia ipc call quicknote toggle     # toggle quick notes
op-caelestia ipc call voicetype toggle     # toggle voice typing
```

For a local checkout (without the package):

```bash
./scripts/startup-shell.sh ipc show
./scripts/startup-shell.sh ipc call nexus open
```
