<!-- Omoji file: README.md - project documentation -->
# Omoji

> A glassmorphic desktop emoji picker and clipboard history manager — built natively for **Linux** and **macOS** by **Aeroclipse Proprietary Limited**.

One keyboard shortcut. Every emoji. Your full clipboard history. `Super + X` on Linux, `Cmd + .` on macOS.

---

## Get Omoji

[![Get it from the Snap Store](https://snapcraft.io/static/images/badges/en/snap-store-black.svg)](https://snapcraft.io/omoji)

**[GitHub Releases →](https://github.com/Aeroclipse-Proprietary-Limited/Omoji/releases)**

```bash
sudo apt install ./omoji_1.2.5_amd64.deb
# or
sudo dnf install ./omoji-1.2.5-1.x86_64.rpm
```

### Wayland auto-paste

Wayland restricts apps from sending keyboard input to other apps. On Ubuntu,
Omoji can use `ydotool` when its user service has access to `/dev/uinput`;
compositors that support virtual-keyboard clients may also work with `wtype`.
To opt into uinput-based auto-paste on a Debian package installation:

```bash
sudo apt install ydotool
sudo install -D -m 0644 /usr/share/omoji/99-omoji-uinput.rules /etc/udev/rules.d/99-omoji-uinput.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --action=change --sysname-match=uinput
systemctl --user enable --now ydotool.service
```

The udev rule grants the active desktop user's processes permission to create
virtual keyboard events. Only enable it if you are comfortable with that
capability. Selected text remains on the clipboard if no supported input
backend is available.

### Keyboard input and privacy

Wayland isolates applications from keyboard input in other apps, so Omoji
cannot generally read what you type elsewhere through the normal desktop input
API. When Live Emoji Predictions is enabled and the system allows keyboard
event access, Omoji briefly keeps recent input in volatile memory to process it
and show suggestions. This temporary buffer is cleared as you continue typing
or move between words; it is not saved to disk. Auto-paste sends synthetic
keyboard events only to paste selected text and does not record your typing.

---

## What's Inside

| | |
|---|---|
| 📋 Clipboard History | Pin, edit, copy, and delete entries |
| 😀 Emoji Search | Instant full-color results |
| 🔒 Privacy Mode | Pause tracking on demand |
| 🎨 Themes | Dark, light, or system-synced |
| 🔔 Alarms & Timers | Built-in productivity tools |
| 📦 Backup & Import | Take your data anywhere |

There's more inside — explore at your own pace.

Omoji checks GitHub Releases once per day for the latest published release tag.
When a newer version is available, the app title glows and links to GitHub
Releases. This check does not send clipboard contents or app usage data; GitHub
receives ordinary connection metadata, such as your IP address.

---

## For Developers

Omoji is open source. Clone it, run it, make it yours.

```bash
git clone https://github.com/Aeroclipse-Proprietary-Limited/Omoji.git
cd Omoji && flutter pub get && flutter run -d linux
```

Or go further — developers whose contributions are visible on GitHub each month earn **BWP 4,000/month** from Aeroclipse. The best find a permanent home here.

**[Join Aeroclipse → aeroclipse-bw.web.app](https://aeroclipse-bw.web.app)**

---

## Support & Contact

**🌐 [aeroclipse-bw.web.app](https://aeroclipse-bw.web.app)**

---

## License

Licensed under [GPL-3.0](license.md) · Developed by **Aeroclipse Proprietary Limited**