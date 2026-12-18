# Omoji file: test/omoji_paste_test.py - automated test coverage
import importlib.util
import pathlib
import subprocess
import unittest
from unittest.mock import patch


SCRIPT_PATH = pathlib.Path(__file__).resolve().parents[1] / "scripts" / "omoji_paste.py"
SPEC = importlib.util.spec_from_file_location("omoji_paste", SCRIPT_PATH)
omoji_paste = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(omoji_paste)


class OmojiPasteTest(unittest.TestCase):
    def test_wayland_tries_wtype_before_ydotool(self):
        with (
            patch.dict("os.environ", {"WAYLAND_DISPLAY": "wayland-0"}),
            patch.object(omoji_paste, "try_uinput_paste", return_value=False),
            patch.object(omoji_paste, "try_wtype_paste", return_value=True) as wtype,
            patch.object(omoji_paste, "try_ydotool_paste", return_value=True) as ydotool,
            patch.object(omoji_paste.sys, "argv", ["omoji_paste.py", "🙂"]),
        ):
            with self.assertRaises(SystemExit) as exit_result:
                omoji_paste.main()

        self.assertEqual(exit_result.exception.code, 0)
        wtype.assert_called_once()
        ydotool.assert_not_called()

    def test_wayland_falls_back_to_ydotool_then_uinput_never_xdotool(self):
        with (
            patch.dict("os.environ", {"WAYLAND_DISPLAY": "wayland-0"}),
            patch.object(omoji_paste, "try_wtype_paste", return_value=False),
            patch.object(omoji_paste, "try_ydotool_paste", return_value=False) as ydotool,
            patch.object(omoji_paste, "try_uinput_paste", return_value=True) as uinput,
            patch.object(omoji_paste, "try_xdotool_paste", return_value=True) as xdotool,
            patch.object(omoji_paste.sys, "argv", ["omoji_paste.py", "🙂"]),
        ):
            with self.assertRaises(SystemExit) as exit_result:
                omoji_paste.main()

        self.assertEqual(exit_result.exception.code, 0)
        ydotool.assert_called_once()
        uinput.assert_called_once()
        xdotool.assert_not_called()

    def test_ydotool_uses_raw_keycodes_for_ydotool_1_0_and_named_for_0_1(self):
        help_1_0 = subprocess.CompletedProcess(
            ["ydotool", "key", "--help"],
            0,
            stdout="Since there's no way to know... we're using raw keycodes now.\nSyntax: <keycode>:<pressed>\n",
            stderr="",
        )
        with patch.object(omoji_paste.subprocess, "run", return_value=help_1_0):
            self.assertEqual(
                omoji_paste._ydotool_paste_command(),
                ["ydotool", "key", "29:1", "47:1", "47:0", "29:0"],
            )

        help_0_1 = subprocess.CompletedProcess(
            ["ydotool", "key", "--help"],
            0,
            stdout="Usage: ydotool key [OPTION]... [KEY]...\n",
            stderr="",
        )
        with patch.object(omoji_paste.subprocess, "run", return_value=help_0_1):
            self.assertEqual(
                omoji_paste._ydotool_paste_command(),
                ["ydotool", "key", "ctrl+v"],
            )

    def test_ydotool_tries_fallback_socket_if_default_fails(self):
        calls = []

        def fake_run(cmd, env=None, capture_output=True, timeout=2):
            calls.append((cmd, None if env is None else env.get("YDOTOOL_SOCKET")))
            if env and env.get("YDOTOOL_SOCKET") == "/tmp/.ydotool_socket":
                return subprocess.CompletedProcess(cmd, 0)
            return subprocess.CompletedProcess(cmd, 1)

        with (
            patch.dict("os.environ", {}, clear=True),
            patch.object(omoji_paste, "_ydotool_paste_command", return_value=["ydotool", "key", "29:1", "47:1", "47:0", "29:0"]),
            patch.object(omoji_paste.os.path, "exists", side_effect=lambda p: p == "/tmp/.ydotool_socket"),
            patch.object(omoji_paste.subprocess, "run", side_effect=fake_run),
        ):
            self.assertTrue(omoji_paste.try_ydotool_paste())

        self.assertEqual(
            calls,
            [
                (["ydotool", "key", "29:1", "47:1", "47:0", "29:0"], None),
                (["ydotool", "key", "29:1", "47:1", "47:0", "29:0"], "/tmp/.ydotool_socket"),
            ],
        )


if __name__ == "__main__":
    unittest.main()
