#!/usr/bin/env python3
# Omoji file: scripts/omoji_paste.py - build and maintenance automation
import fcntl
import os
import struct
import subprocess
import sys
import time

# Linux input event / uinput constants (from <linux/input-event-codes.h> and <linux/uinput.h>).
EV_SYN = 0x00
EV_KEY = 0x01
SYN_REPORT = 0x00
KEY_LEFTCTRL = 29
KEY_LEFTSHIFT = 42
KEY_V = 47
KEY_RIGHTSHIFT = 54
KEY_LEFTALT = 56
KEY_RIGHTCTRL = 97
KEY_RIGHTALT = 100
KEY_LEFTMETA = 125
KEY_RIGHTMETA = 126
MODIFIER_KEYCODES = (
    KEY_LEFTMETA,
    KEY_RIGHTMETA,
    KEY_LEFTALT,
    KEY_RIGHTALT,
    KEY_LEFTSHIFT,
    KEY_RIGHTSHIFT,
    KEY_LEFTCTRL,
    KEY_RIGHTCTRL,
)

UI_DEV_CREATE = 0x5501
UI_DEV_DESTROY = 0x5502
UI_DEV_SETUP = 0x405C5503
UI_SET_EVBIT = 0x40045564
UI_SET_KEYBIT = 0x40045565


def release_all_modifiers(ui, ec):
    for key in [
        ec.KEY_LEFTMETA,
        ec.KEY_RIGHTMETA,
        ec.KEY_LEFTALT,
        ec.KEY_RIGHTALT,
        ec.KEY_LEFTSHIFT,
        ec.KEY_RIGHTSHIFT,
        ec.KEY_LEFTCTRL,
        ec.KEY_RIGHTCTRL,
    ]:
        ui.write(ec.EV_KEY, key, 0)
    ui.syn()


def _emit_raw_event(fd, ev_type, code, value):
    os.write(fd, struct.pack('llHHi', 0, 0, ev_type, code, value))


def _try_raw_uinput_paste():
    fd = None
    created = False
    try:
        fd = os.open('/dev/uinput', os.O_WRONLY | os.O_NONBLOCK)
        fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
        for keycode in (*MODIFIER_KEYCODES, KEY_V):
            fcntl.ioctl(fd, UI_SET_KEYBIT, keycode)

        setup = struct.pack(
            '=HHHH80sI',
            0x03,  # BUS_USB
            0x1234,
            0x5678,
            1,
            b'omoji-uinput',
            0,
        )
        fcntl.ioctl(fd, UI_DEV_SETUP, setup)
        fcntl.ioctl(fd, UI_DEV_CREATE)
        created = True

        time.sleep(0.05)
        for keycode in MODIFIER_KEYCODES:
            _emit_raw_event(fd, EV_KEY, keycode, 0)
        _emit_raw_event(fd, EV_SYN, SYN_REPORT, 0)
        time.sleep(0.02)

        _emit_raw_event(fd, EV_KEY, KEY_LEFTCTRL, 1)
        _emit_raw_event(fd, EV_KEY, KEY_V, 1)
        _emit_raw_event(fd, EV_SYN, SYN_REPORT, 0)
        time.sleep(0.03)
        _emit_raw_event(fd, EV_KEY, KEY_V, 0)
        _emit_raw_event(fd, EV_KEY, KEY_LEFTCTRL, 0)
        _emit_raw_event(fd, EV_SYN, SYN_REPORT, 0)
        return True
    except Exception:
        return False
    finally:
        if fd is not None:
            if created:
                try:
                    fcntl.ioctl(fd, UI_DEV_DESTROY)
                except Exception:
                    pass
            try:
                os.close(fd)
            except Exception:
                pass


def try_uinput_paste():
    try:
        from evdev import UInput, ecodes as e
    except ImportError:
        return _try_raw_uinput_paste()
    except Exception:
        return False

    try:
        ui = UInput()
        time.sleep(0.05)
        release_all_modifiers(ui, e)
        time.sleep(0.02)

        # Press Ctrl+V
        ui.write(e.EV_KEY, e.KEY_LEFTCTRL, 1)
        ui.write(e.EV_KEY, e.KEY_V, 1)
        ui.syn()
        time.sleep(0.03)
        ui.write(e.EV_KEY, e.KEY_V, 0)
        ui.write(e.EV_KEY, e.KEY_LEFTCTRL, 0)
        ui.syn()
        ui.close()
        return True
    except Exception:
        return _try_raw_uinput_paste()


def try_xdotool_paste():
    try:
        res = subprocess.run(
            ['xdotool', 'key', '--clearmodifiers', 'ctrl+v'],
            capture_output=True,
            timeout=2,
        )
        return res.returncode == 0
    except Exception:
        return False


def try_wtype_paste():
    try:
        res = subprocess.run(
            ['wtype', '-M', 'ctrl', '-k', 'v', '-m', 'ctrl'],
            capture_output=True,
            timeout=2,
        )
        return res.returncode == 0
    except Exception:
        return False


def try_wtype_text(text):
    try:
        res = subprocess.run(['wtype', '--', text], capture_output=True, timeout=2)
        return res.returncode == 0
    except Exception:
        return False


def _ydotool_uses_raw_keycodes():
    try:
        res = subprocess.run(
            ['ydotool', 'key', '--help'],
            capture_output=True,
            text=True,
            timeout=1,
        )
        help_text = f"{res.stdout or ''}\n{res.stderr or ''}".lower()
        return '<keycode>' in help_text or 'raw keycodes' in help_text
    except Exception:
        return False


def _ydotool_paste_command():
    if _ydotool_uses_raw_keycodes():
        # ydotool 1.0+ (e.g. Ubuntu 26.04's 1.0.4) silently treats named keys
        # like 'ctrl+v' as a no-op delay while still returning exit code 0.
        return ['ydotool', 'key', '29:1', '47:1', '47:0', '29:0']
    return ['ydotool', 'key', 'ctrl+v']


def _ydotool_candidate_envs():
    if os.environ.get('YDOTOOL_SOCKET'):
        return [None]

    candidates = []
    runtime_dir = os.environ.get('XDG_RUNTIME_DIR')
    if runtime_dir:
        candidates.append(os.path.join(runtime_dir, '.ydotool_socket'))
    if hasattr(os, 'getuid'):
        candidates.append(f'/run/user/{os.getuid()}/.ydotool_socket')
    candidates.append('/tmp/.ydotool_socket')

    envs = [None]
    seen = set()
    for socket_path in candidates:
        if socket_path in seen or not os.path.exists(socket_path):
            continue
        seen.add(socket_path)
        env = os.environ.copy()
        env['YDOTOOL_SOCKET'] = socket_path
        envs.append(env)
    return envs


def try_ydotool_paste():
    command = _ydotool_paste_command()
    for env in _ydotool_candidate_envs():
        try:
            res = subprocess.run(
                command,
                env=env,
                capture_output=True,
                timeout=2,
            )
            if res.returncode == 0:
                return True
        except Exception:
            continue
    return False


def try_dotool_paste():
    try:
        res = subprocess.run(
            ['dotool'],
            input='key ctrl+v\n',
            text=True,
            capture_output=True,
            timeout=2,
        )
        return res.returncode == 0
    except Exception:
        return False


def try_xdotool_text(text):
    try:
        res = subprocess.run(
            ['xdotool', 'type', '--clearmodifiers', text],
            capture_output=True,
            timeout=2,
        )
        return res.returncode == 0
    except Exception:
        return False


def main():
    text = sys.argv[1] if len(sys.argv) > 1 else ''
    is_wayland = bool(
        os.environ.get('WAYLAND_DISPLAY')
        or os.environ.get('XDG_SESSION_TYPE') == 'wayland'
    )

    if is_wayland:
        # xdotool can exit 0 on Wayland without delivering keys to native apps.
        # Prefer Wayland-native wtype when supported (wlroots), then ydotoold
        # and direct /dev/uinput (GNOME/KDE), and never treat xdotool as success.
        if try_wtype_paste():
            sys.exit(0)
        if try_ydotool_paste():
            sys.exit(0)
        if try_uinput_paste():
            sys.exit(0)
        if text and try_wtype_text(text):
            sys.exit(0)
    else:
        if try_uinput_paste():
            sys.exit(0)
        if try_xdotool_paste():
            sys.exit(0)
        if try_wtype_paste():
            sys.exit(0)
        if text and try_wtype_text(text):
            sys.exit(0)
        if try_ydotool_paste():
            sys.exit(0)
        if try_dotool_paste():
            sys.exit(0)
        if text and try_xdotool_text(text):
            sys.exit(0)
    sys.exit(1)


if __name__ == '__main__':
    main()
