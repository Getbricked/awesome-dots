# awesome-dots

Dynamic tiling + scrolling + floating AwesomeWM dots

Lockscreen + Screenshot + Dashboard inspired by [Nanoka](https://github.com/nhktmdzhg/)

![awesome](https://getbricked.github.io/awesome.png)

## Features

- **Wi-Fi panel** — left-click the Wi-Fi icon for a native Mocha panel (network list, filter, connect, password prompt, saved profiles, info, radio toggle); right-click keeps `nmtui`.
- **Bluetooth panel** — left-click the Bluetooth icon for a matching panel (live scan, pair/connect/disconnect/forget, details, paired list); right-click opens Blueman. Includes `scripts/bluetooth-repair.sh` and a "Repair & Connect" fallback for stale pairing/key issues.
- **Calendar rewrite** — large Google-Calendar-style panel (month grid, mini month, upcoming, day panel, agenda) with multiple local notes per day, multiline editor with cursor, explicit save/cancel/delete and dirty guards. Notes live in hidden `~/.notes` (old `~/notes` files auto-migrated). Dropdown animation is controlled by `calendar` in `config/animation.lua`.
- **Daily Notes** — `Mod + n` opens a calendar-style popup with a scrollable day strip and a per-day task list (time, checkbox, text, inline add/edit, done toggle, delete, mouse + keyboard). Tasks are stored as Markdown checkboxes in `~/.notes-daily/YYYY-MM-DD.md`. Dropdown animation is controlled by `daily_notes` in `config/animation.lua` (off by default).
- **KDE Connect battery tray** — separate pill right of the systray showing the first reachable paired KDE Connect device with a battery (icon, charge, charging state); left-click opens `kdeconnect-app`, hidden when no device is connected.
- **Lockscreen** — weather, lock and Now Playing boxes centered; read-only calendar box on the left with month grid and note details, and today's task list on the right; uniform Mocha `surface0` 80% opacity.

## Keybinds

### Launchers

| Key | Action |
|---|---|
| `Mod + Enter` | Open terminal (kitty) |
| `Mod + d` | Application launcher (rofi drun) |
| `Mod + Alt + v` | Clipboard manager (clipmenu via rofi) |
| `Mod + e` | File manager (thunar) |
| `Mod + b` | Browser (about:blank) |
| `Mod + v` | Volume control (pavucontrol) |
| `Mod + a` | Dashboard |
| `Mod + c` | Calendar |
| `Mod + w` | Wallpaper menu |
| `Mod + p` | Notification center |
| `Mod + n` | Daily Notes |

### Window Management

| Key | Action |
|---|---|
| `Mod + f` | Toggle fullscreen |
| `Mod + q` | Close window gracefully |
| `Mod + Shift + q` | Force kill window (SIGKILL) |
| `Mod + space` | Toggle floating / centered |
| `Mod + Ctrl + space` | Cycle tiling layouts |
| `Mod + s` | Stream-park current tag (keep windows mapped across tags) |

### Focus & Navigation

| Key | Action |
|---|---|
| `Alt + Tab` | Window switcher (windows on current tag, hold Alt) |
| `Mod + Tab` | Tag switcher (tags with windows, hold Mod) |
| `Mod + ← ↑ → ↓` | Focus window in direction |
| `Mod + Escape` | Jump to previous tag |

### Tags (Workspaces)

| Key | Action |
|---|---|
| `Mod + 1-9` | Switch to tag N |
| `Mod + Shift + 1-9` | Move window to tag N and switch |
| `Mod + Ctrl + Shift + 1-9` | Toggle window on tag N |

### Layouts

| Key | Action |
|---|---|
| `Mod + Numpad 1-9` | Set layout by index |

### Resize & Master

| Key | Action (tiled) | Action (floating) |
|---|---|---|
| `Mod + Shift + ←` | Decrease master width | Resize window left |
| `Mod + Shift + →` | Increase master width | Resize window right |
| `Mod + Shift + ↑` | Increase master clients | Resize window up |
| `Mod + Shift + ↓` | Decrease master clients | Resize window down |

### Swap & Move Between Screens

| Key | Action |
|---|---|
| `Mod + Alt + ←/→` | Swap window with neighbor (cross-screen) |
| `Mod + Ctrl + ←/→` | Move window to adjacent tag/screen |

### Media & Hardware

| Key | Action |
|---|---|
| `XF86MonBrightnessUp/Down` | Brightness ±10% |
| `XF86AudioRaiseVolume` | Volume +5% |
| `XF86AudioLowerVolume` | Volume -5% |
| `XF86AudioMute` | Toggle mute |
| `XF86AudioMicMute` | Toggle mic mute |
| `XF86AudioPlay/Pause` | Play/Pause (playerctl) |
| `XF86AudioPrev/Next` | Previous/Next track |
| `XF86AudioStop` | Stop playback |
| `XF86TouchpadToggle` | Disable touchpad |
| `XF86WLAN` | Toggle Wi-Fi |
| `XF86Bluetooth` | Restart Bluetooth |
| `XF86Sleep` | Suspend |

### Screen Capture

| Key | Action |
|---|---|
| `Print Sc / Mod + Ctrl + s` | Fullscreen screenshot (copied to clipboard) |
| `Mod + Shift + s` | Interactive screenshot (copied to clipboard) |

### System

| Key | Action |
|---|---|
| `Mod + Ctrl + r` | Restart AwesomeWM |
| `Mod + Ctrl + q` | Quit AwesomeWM |
| `Mod + l` | Lock screen |
| `Mod + n` | Daily Notes |
| `Mod + Shift + n` | Nightmode menu (redshift) |
| `Mod + Shift + b` | Toggle top bar (wibar) |
| `Mod + p` | Notification center (recent + older notifications) |
| `Mod + h` | Keybinds help |

### Mouse

| Action | Function |
|---|---|
| Right-click on desktop | Application launcher (rofi) |
| Left-click date/time | Calendar |
| Right-click date/time | Dashboard |
| Scroll up/down on desktop | Previous/next tag |
| `Mod + Left click` | Move window |
| `Mod + Right click` | Resize window |
