# RUN: %{python} %s

"""Unit tests for lit.LitConfig."""

import contextlib
import io
import os
import platform
from pathlib import Path
import shlex
import shutil
import tempfile
from types import SimpleNamespace
from unittest import mock
import unittest

from lit.LitConfig import LitConfig
from lit.TestRunner import executeScript


def make_lit_config():
    return LitConfig(
        progname="lit",
        path=[],
        diagnostic_level="note",
        useValgrind=False,
        valgrindLeakCheck=False,
        valgrindArgs=[],
        noExecute=False,
        debug=False,
        isWindows=(platform.system() == "Windows"),
        order="smart",
        params={},
    )


class TestWriteMessage(unittest.TestCase):
    def test_note_survives_getsourcefile_returning_none(self):
        """note() must not crash when the caller's frame has no source file.

        inspect.getsourcefile() returns None when the calling frame's source is
        not on disk and not in linecache (e.g. lit packaged into a zip/archive).
        _write_message() then used to do os.path.abspath(None), raising a
        TypeError and turning an informational note into a fatal error. Simulate
        that frame by exec'ing a note() call compiled with a filename that does
        not exist on disk.
        """
        lit_config = make_lit_config()

        # co_filename points at a path that is not on disk and not in
        # linecache, so inspect.getsourcefile() on this frame returns None.
        fake_filename = "/nonexistent/packaged/lit.cfg.py"
        code = compile(
            "lit_config.note('a note from a frame with no source file')",
            fake_filename,
            "exec",
        )

        captured = io.StringIO()
        with contextlib.redirect_stderr(captured):
            # Must not raise TypeError: expected str, ... not NoneType.
            exec(code, {"lit_config": lit_config})

        # The message is still emitted, tagged with the frame's co_filename.
        # Compare on the basename only: _write_message runs the path through
        # os.path.abspath(), which on Windows rewrites separators and prepends a
        # drive, so the original string is not preserved verbatim.
        output = captured.getvalue()
        self.assertIn(os.path.basename(fake_filename), output)
        self.assertIn("note:", output)
        self.assertIn("a note from a frame with no source file", output)


@unittest.skipIf(platform.system() == "Windows", "POSIX shell selection")
class TestShellSelection(unittest.TestCase):
    def test_broken_path_candidate_and_numeric_darwin_version(self):
        real_bash = shutil.which("bash")
        if not real_bash:
            self.skipTest("Bash unavailable")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            paths = []
            for name, version in (("broken", None), ("older", "19.2.0"),
                                  ("newer", "19.10.0")):
                directory = root / name
                directory.mkdir()
                shell = directory / "bash"
                body = "exit 0\n" if version is None else (
                    'case "$2" in *llvm-bash-ok*) printf "llvm-bash-ok:' +
                    version + '"; exit 0;; esac\nexec ' +
                    shlex.quote(real_bash) + ' "$@"\n')
                shell.write_text("#!/bin/sh\n" + body)
                shell.chmod(0o755)
                paths.append(str(directory))

            config = make_lit_config()
            config.path = paths
            with mock.patch.dict(os.environ, {"WHP_BUILD_BASH": "", "CONFIG_SHELL": ""}), \
                 mock.patch("platform.system", return_value="Darwin"):
                # The first PATH hit is an exit-zero non-shell; then an older
                # version. Numeric ordering must choose 19.10 instead of 19.2.
                self.assertEqual(config.getBashPath(), str(root / "newer/bash"))
            config = make_lit_config()
            config.path = paths
            with mock.patch.dict(os.environ, {"WHP_BUILD_BASH": "", "CONFIG_SHELL": ""}), \
                 mock.patch("platform.system", return_value="Linux"):
                self.assertEqual(config.getBashPath(), str(root / "older/bash"))

            config = make_lit_config()
            config.path = paths
            selected = str(root / "older/bash")
            with mock.patch.dict(os.environ, {"WHP_BUILD_BASH": selected}), \
                 mock.patch("platform.system", return_value="Darwin"):
                self.assertEqual(config.getBashPath(), selected)

            config = make_lit_config()
            posix_alias = root / "sh"
            posix_alias.symlink_to(real_bash)
            self.assertIsNone(config._bashVersion(str(posix_alias)))
            with mock.patch.dict(os.environ, {"WHP_BUILD_BASH": str(root / "broken/bash")}), \
                 contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                config.getBashPath()

    def test_no_bash_external_script_uses_compatible_zsh(self):
        zsh = shutil.which("zsh")
        if not zsh:
            self.skipTest("Zsh unavailable")
        config = make_lit_config()
        config.bashPath = ""
        with tempfile.TemporaryDirectory() as tmp:
            with mock.patch.dict(os.environ, {"CONFIG_SHELL": zsh}):
                command = config.getExternalShellCommand(True)
                self.assertEqual(command, [zsh, "--emulate", "sh", "-f"])
                test = SimpleNamespace(
                    config=SimpleNamespace(environment=dict(os.environ), pipefail=True,
                                           maxIndividualTestTime=5),
                    getFullName=lambda: "external-zsh")
                out, err, status, *_ = executeScript(
                    test, config, str(Path(tmp) / "probe"), ["printf selected", "false | true"], tmp)
                self.assertEqual(out, "selected")
                self.assertNotEqual(status, 0, err)

    def test_non_pipefail_fallback_is_not_used_for_pipefail(self):
        dash = shutil.which("dash")
        if not dash:
            self.skipTest("Dash unavailable")
        config = make_lit_config()
        config.bashPath = ""
        with mock.patch.dict(os.environ, {"CONFIG_SHELL": dash}), \
             mock.patch.object(config, "_shellCandidates", return_value=[]):
            self.assertEqual(config.getExternalShellCommand(False), [dash])
            # Some newer shells implement POSIX.1-2024 pipefail. Only assert
            # rejection if the actual candidate lacks that capability.
            if config._probeShell([dash], "set -o pipefail; false | true; test $? -ne 0") is None:
                with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                    config.getExternalShellCommand(True)



if __name__ == "__main__":
    unittest.main()
