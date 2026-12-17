# Morpher

A Dynamic-Island-style desktop shell for Hyprland, written in QML on [Quickshell](https://quickshell.org).
The whole shell is a single black island at the top of the screen. It morphs between a clock, live
activities, a control center and full panels, instead of a bar with separate popup windows.

<p align="center">
  <img src="docs/idle.png" height="56" alt="Idle: the clock">&nbsp;&nbsp;
  <img src="docs/strip.png" height="56" alt="Two activities side by side: music and a package update">
</p>
<p align="center">
  <img src="docs/control-center.png" width="620" alt="The control center inside the island">
</p>

## What it does

**The island**
- Collapsed: a centered clock. Hover shows the date and workspaces. A workspace switch flashes the workspace pills in place.
- One island, spring-animated: every panel, card and popup is drawn inside it, never in a window of its own.
- A progress line runs along the island's own outline for long jobs (`track <command>`, Steam downloads).

**Live activities** (shown side by side in the island, each with a small strip view and a full card)
- Music, with controls · Battery · Recording · Privacy (mic / camera / screen-share in use)
- Phone calls through KDE Connect + ADB (answer / decline from the desktop)
- Package updates: animated Pac-Man progress for pacman/yay runs
- Reminders · System vitals (CPU, memory, temperature) · Drop shelf for files, links and images

<table>
  <tr>
    <td><img src="docs/activity-update.webp" alt="Package update with Pac-Man progress"></td>
    <td><img src="docs/activity-vitals.webp" alt="System vitals"></td>
  </tr>
  <tr>
    <td><img src="docs/activity-rec.webp" alt="Screen recording"></td>
    <td><img src="docs/activity-jobs.webp" alt="A long job's progress on the island's outline"></td>
  </tr>
</table>

**Panels**
- Control center: Wi-Fi, battery, Bluetooth and volume, an icon wheel and a notification wheel
- Wi-Fi, Bluetooth, audio, display, power, weather and tray menus
- Clipboard history, emoji picker, wallpaper and theme picker, Wi-Fi QR share
- Network and disk speed tests, AI-agent usage limits

**System**
- Notifications with history, OSD for volume/brightness, lock screen (PAM), polkit agent, idle handling, night light
- One menu for everything (apps, capture, share, tools, system, settings) with search and an `=` engineering
  calculator that understands SI prefixes and parallel resistors (`=4.7k || 10k`)
- 20 themes; a theme switch recolors the shell, Hyprland, the terminal, tmux, btop, Neovim, Chromium-based browsers and GTK apps

<p align="center">
  <img src="docs/menu.png" width="780" alt="The Morpher menu and its Capture submenu">
</p>

## Design

- `core/` decides **what** is on screen and how big the island is; `Island/` decides **how** it looks
  (shape, glow, motion); modules only provide content and a size.
- Every feature is a self-contained module (`modules/activities|panels|popups|system/<name>`) with a
  `Data / Activity / Card` split, switched on by one line in `settings/shell.json`.
- Only `core/compositor/` talks to Hyprland, so another compositor means rewriting one folder.
- Every activity has a fake mode for testing (`morpher-test-activity <name>`).

## Requirements

Tested on my own machine only: Arch Linux, **Hyprland 0.57** (Lua config), **Quickshell 0.3.2**.

- Fonts: Inter and a Nerd Font
- Core tools: `jq`, `uwsm`, `libnotify`, `wl-clipboard`, `curl`, `inotify-tools`, `gum`
- Per feature (optional): `grim` + `slurp` (capture), `gpu-screen-recorder`, `tesseract` (OCR), `zbar` + `qrencode` (QR),
  `hyprpicker`, `hyprsunset`, `brightnessctl`, `networkmanager`, `bluez-utils`, `upower`, `power-profiles-daemon`,
  `kdeconnect` + `android-tools` (phone), `libqalculate`, `mpvpaper`, `ffmpeg`, `imagemagick`

## Install

> Morpher is my daily desktop, not a packaged product yet: it expects a Hyprland config that binds its
> keys. The steps below are what it needs; there is no installer.

```sh
git clone https://github.com/alpaltintas319/morpher ~/.config/morpher
```

1. Put `~/.config/morpher/scripts` on your `PATH` and set `MORPHER_PATH=$HOME/.config/morpher`
   (for uwsm sessions: `~/.config/uwsm/env`).
2. Start `morpher-shell-launch` from your Hyprland autostart (Lua config: `hl.exec_cmd("morpher-shell-launch")`).
3. Bind keys to its commands, for example:

   | Key | Command |
   |---|---|
   | Super + Space | `morpher-menu toggle root` |
   | Super + C | `morpher-shell notch toggle` |
   | Super + Ctrl + C | `morpher-menu toggle capture` |
   | Super + scroll | `morpher-shell notch browse back` / `forward` |

`morpher-shell-restart` reloads the shell after changes.

## Credits

The stock themes in `settings/themes/` come from [Omarchy](https://github.com/basecamp/omarchy) (MIT);
see `settings/themes/CREDITS.md`. Everything else is my own work.

## License

[MIT](LICENSE) © 2026 A. Alptuğ Altıntaş
