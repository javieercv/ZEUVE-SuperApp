import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class EngineSigningPolicyTests(unittest.TestCase):
    def test_yt_dlp_keeps_original_signature(self):
        script = (ROOT / "Scripts/sign_embedded_engines.sh").read_text()
        preserved = script.split("PRESERVED_EXECUTABLES=(", 1)[1].split(")", 1)[0]
        resigned = script.split("RESIGNED_EXECUTABLES=(", 1)[1].split(")", 1)[0]

        self.assertIn('"yt-dlp/yt-dlp_macos"', preserved)
        self.assertIn('"deno/deno"', preserved)
        self.assertNotIn("yt-dlp", resigned)
        self.assertNotIn("deno/deno", resigned)
        self.assertIn('"gallery-dl/gallery-dl"', resigned)
        self.assertIn('"instaloader/instaloader-zeuve"', resigned)
        self.assertIn('social_engine.entitlements', script)
        self.assertIn('/bin/cp -p "$source_executable" "$executable"', script)
        self.assertIn('for relative in "${RESIGNED_EXECUTABLES[@]}"', script)
        self.assertIn("codesign --force --options runtime", script)
        self.assertIn('verify_packaged_engines_macos.sh" "$APP_PATH"', script)

    def test_packaged_verifier_runs_yt_dlp_version(self):
        script = (ROOT / "Scripts/verify_packaged_engines_macos.sh").read_text()
        self.assertIn('YTDLP="$ENGINE_ROOT/yt-dlp/yt-dlp_macos"', script)
        self.assertIn('"$YTDLP" --version', script)
        self.assertIn('"$DENO" eval', script)
        self.assertIn("ZEUVE_DENO_JIT_OK", script)
        self.assertIn("codesign --verify --strict", script)
        self.assertIn("bundleSHA256", script)
        self.assertIn("bundleFileCount", script)
        self.assertIn("exit 1", script)

    def test_terminal_build_rechecks_final_app(self):
        script = (ROOT / "Scripts/build_macos.sh").read_text()
        self.assertIn('APP_PATH="build/DerivedData/Build/Products/$CONFIGURATION/ZEUVE.app"', script)
        self.assertIn("clean build", script)
        self.assertIn('verify_packaged_engines_macos.sh "$APP_PATH"', script)
        self.assertIn('codesign --verify --deep --strict --verbose=2 "$APP_PATH"', script)

    def test_release_disables_base_entitlements_only_for_target_release(self):
        import re
        import plistlib

        project = (ROOT / "ZEUVE.xcodeproj/project.pbxproj").read_text()
        blocks = re.findall(r"isa = XCBuildConfiguration;.*?name = (?:Debug|Release);", project, re.S)
        target_blocks = [block for block in blocks if "CODE_SIGN_ENTITLEMENTS" in block]
        self.assertEqual(len(target_blocks), 2)
        for block in target_blocks:
            if "name = Release;" in block:
                self.assertIn("CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO;", block)
            else:
                self.assertNotIn("CODE_SIGN_INJECT_BASE_ENTITLEMENTS", block)
            self.assertNotIn("get-task-allow", block)
        entitlements = plistlib.loads((ROOT / "Resources/ZEUVE.entitlements").read_bytes())
        self.assertTrue(entitlements["com.apple.security.automation.apple-events"])
        self.assertNotIn("com.apple.security.get-task-allow", entitlements)

    def test_final_signature_guard_rejects_debugging_in_release(self):
        import contextlib
        import io
        import plistlib
        import subprocess
        import tempfile
        from unittest.mock import patch

        script = (ROOT / "Scripts/build_macos.sh").read_text().split("<<'PY'", 1)[1].split("\nPY", 1)[0]
        version = (ROOT / "VERSION").read_text().strip().split(".")
        with tempfile.TemporaryDirectory() as temporary:
            app = Path(temporary)
            (app / "Contents").mkdir()
            (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleShortVersionString": ".".join(version[:3]),
                "ZEUVEReleaseRevision": version[3],
                "NSAppleEventsUsageDescription": "Fixture",
                "CFBundleExecutable": "ZEUVE",
            }))
            for configuration, allows_debug, rejects in [("Release", True, True), ("Release", False, False), ("Debug", True, False)]:
                authorizations = {"com.apple.security.automation.apple-events": True}
                if allows_debug:
                    authorizations["com.apple.security.get-task-allow"] = True

                def run(arguments, **kwargs):
                    if "--entitlements" in arguments:
                        return subprocess.CompletedProcess(arguments, 0, stdout=plistlib.dumps(authorizations), stderr=b"")
                    return subprocess.CompletedProcess(arguments, 0, stdout="", stderr="flags=0x10000(runtime)")

                with patch("sys.argv", ["fixture", str(app), configuration]), patch("subprocess.run", side_effect=run), contextlib.redirect_stdout(io.StringIO()):
                    if rejects:
                        with self.assertRaisesRegex(SystemExit, "Release contiene get-task-allow"):
                            exec(compile(script, "build-signature-check", "exec"), {})
                    else:
                        exec(compile(script, "build-signature-check", "exec"), {})


if __name__ == "__main__":
    unittest.main()
