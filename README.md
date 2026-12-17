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
Package names below are Arch's; everything is in the official repos except `mpvpaper` and `ookla-speedtest-bin` (AUR).

**Needed to run**

```sh
sudo pacman -S --needed quickshell hyprland uwsm jq socat curl inotify-tools gum libnotify \
  wl-clipboard python python-pillow pipewire wireplumber libpulse xdg-terminal-exec \
  inter-font ttf-jetbrains-mono-nerd
```

**Per feature** (a feature whose tool is missing just doesn't work; the rest of the shell is fine)

| Feature | Packages |
|---|---|
| Screenshots, colour picker | `grim` `slurp` `hyprpicker` |
| Screen recording | `gpu-screen-recorder` |
| Text from screen (OCR), QR codes | `tesseract` `tesseract-data-eng` `zbar` `qrencode` |
| Wi-Fi, Bluetooth | `networkmanager` `iw` `bluez-utils` |
| Battery, power profiles | `upower` `power-profiles-daemon` |
| Brightness (laptop / external monitor) | `brightnessctl` `ddcutil` |
| Night light | `hyprsunset` |
| Music visualiser | `cava` |
| Phone calls | `kdeconnect` `android-tools` |
| Calculator unit conversion | `libqalculate` |
| Paste from clipboard history / emoji insert | `wtype` |
| Animated wallpapers | `mpvpaper` (AUR) `ffmpeg` `imagemagick` |
| Update activity, terminal launchers | `tmux` |
| File picker (share a file, add to the shelf) | `python-gobject` `xdg-desktop-portal` |
| Network speed test | `ookla-speedtest-bin` (AUR) |

## Install

> Morpher is my daily desktop, not a packaged product: there is no installer, and the notes below list
> what you have to set up yourself.

```sh
git clone https://github.com/alpaltintas319/morpher ~/.config/morpher
```

The folder must be exactly `~/.config/morpher`; several scripts expect it there.

1. Put `~/.config/morpher/scripts` on your `PATH` and set `MORPHER_PATH=$HOME/.config/morpher`
   (for uwsm sessions: `~/.config/uwsm/env`).
2. Always start the shell with `morpher-shell-launch`, never with `quickshell` directly: the launcher
   sets `MORPHER_SHELL_ROOT` and puts `scripts/` on the shell's `PATH`, and without them the modules
   are not found. Try it once from a terminal before adding it to autostart (closing that terminal
   closes the shell):

   ```sh
   ~/.config/morpher/scripts/morpher-shell-launch
   ```

   Then start it from your Hyprland autostart, with the full path:

   - `hyprland.lua`: `hl.exec_cmd(os.getenv("HOME") .. "/.config/morpher/scripts/morpher-shell-launch")`
   - `hyprland.conf`: `exec-once = ~/.config/morpher/scripts/morpher-shell-launch`
3. Pick a theme once, which also writes the colour files the shell reads: `morpher-theme-set nord`
   (`ls ~/.config/morpher/settings/themes` lists them).
4. Bind keys to its commands, for example:

   | Key | Command |
   |---|---|
   | Super + Space | `morpher-menu toggle root` |
   | Super + C | `morpher-shell notch toggle` |
   | Super + Ctrl + C | `morpher-menu toggle capture` |
   | Super + scroll | `morpher-shell notch browse back` / `forward` |

   `morpher-menu toggle <id>` opens any menu in `settings/menu.jsonc`; `morpher-shell <target> <method>`
   reaches the rest.

`morpher-shell-restart` reloads the shell after changes.

### Setup notes

These parts need something outside this repo:

- **Lock screen:** it checks the password through the PAM service `morpher-lock-password` and refuses
  to lock without it. The one I use, as `/etc/pam.d/morpher-lock-password`:

  ```
  #%PAM-1.0
  auth       required                    pam_faillock.so preauth silent deny=10 unlock_time=120
  -auth      [success=2 default=ignore]  pam_systemd_home.so
  auth       [success=1 default=bad]     pam_unix.so try_first_pass nullok
  auth       [default=die]               pam_faillock.so authfail deny=10 unlock_time=120
  auth       optional                    pam_permit.so
  auth       required                    pam_env.so
  auth       required                    pam_faillock.so authsucc
  account    include                     system-local-login
  ```
- **Browser colours:** theme switches recolour Chromium-based browsers through a root helper,
  `morpher-theme-set-browser-policy`, that is not included. Without it the rest of the theme switch works.
- **Not included:** `morpher-about` (the About entry) and `morpher-audio-bt-profiles`
  (the Bluetooth audio format picker in the audio panel); those two entries won't work.
- **Wallpapers are not included.** Put images in `settings/wallpapers/<theme>/`.
- **My own hooks:** `settings/hooks/theme-set` (Spotify/Spicetify recolour) and
  `settings/hooks/theme-set.d/10-owe-sync` are personal. Delete them or rename them to `.sample`.

**If you get a plain full-width bar instead of the notch**

The shell was most likely started without `morpher-shell-launch`.

1. Stop every running copy. Stop the launcher first, otherwise it starts the shell again:

   ```sh
   pkill -f morpher-shell-launch; pkill -x quickshell; pkill -x qs
   ```

   This also closes any other Quickshell config you have running.
2. Start it again: `~/.config/morpher/scripts/morpher-shell-launch`
3. Still a bar? Read the log: `journalctl -t morpher-shell -b`

`morpher-shell-restart` starts the shell through a Lua-style `hyprctl` command, so it may not work
with `hyprland.conf`; restart with steps 1–2 there instead.

## Credits

The stock themes in `settings/themes/` come from [Omarchy](https://github.com/basecamp/omarchy) (MIT);
see `settings/themes/CREDITS.md`. Everything else is my own work.

## License

[MIT](LICENSE) © 2026 A. Alptuğ Altıntaş
