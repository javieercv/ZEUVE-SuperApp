from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SOURCES = ROOT / "Sources/ZEUVEApp/DownloaderQuickAccess"


class DownloaderQuickAccessTests(unittest.TestCase):
    @unittest.skipUnless(sys.platform == "darwin" and shutil.which("swiftc"), "Requires macOS and Swift")
    def test_native_browser_contract_and_admission_policy(self):
        """Execute production policy/descriptor code without reading any real tab."""
        with tempfile.TemporaryDirectory(prefix="zeuve-quick-access-test-") as directory:
            directory = Path(directory)
            harness = directory / "ContractTests.swift"
            harness.write_text(r'''
import Foundation
import Carbon

@main struct ContractTests {
    static func main() async throws {
        let url = try QuickAccessPageURL.validate("https://example.org/video?id=123#time")
        precondition(url.host == "example.org")
        let insecurePage = try QuickAccessPageURL.validate("http://example.org/")
        precondition(insecurePage.scheme == "http")
        for invalid in ["file:///tmp/video.mp4", "javascript:alert(1)", "about:blank", "brave://settings", "blob:https://example.org/id", "https://name:secret@example.org/", "https://example.org/\nsecret", "https:///", "https://example.org/" + String(repeating: "a", count: 16_384)] {
            do { _ = try QuickAccessPageURL.validate(invalid); preconditionFailure("Accepted invalid page") }
            catch { precondition(error as? QuickAccessBrowserError == .invalidURL) }
        }
        do { _ = try QuickAccessPageURL.validate(nil); preconditionFailure("Accepted empty page") }
        catch { precondition(error as? QuickAccessBrowserError == .noPage) }

        precondition(QuickAccessBrowser.resolve(bundleIdentifier: "org.mozilla.firefox") == nil)
        precondition(QuickAccessBrowser.resolve(bundleIdentifier: "com.fake.Safari") == nil)
        precondition(QuickAccessBrowser.resolve(bundleIdentifier: "com.brave.Browser")?.family == .chromium)
        precondition(QuickAccessBrowser.resolve(bundleIdentifier: "com.apple.Safari")?.family == .safari)
        precondition(QuickAccessPageAction.resolve(url: url, existingInput: "", hasResults: false, canAnalyze: true) == .analyze)
        precondition(QuickAccessPageAction.resolve(url: url, existingInput: "https://example.org/other", hasResults: true, canAnalyze: true) == .offerReplacement)
        precondition(QuickAccessPageAction.resolve(url: url, existingInput: "https://example.org/other", hasResults: false, canAnalyze: true) == .offerReplacement)
        precondition(QuickAccessPageAction.resolve(url: url, existingInput: "", hasResults: true, canAnalyze: true) == .offerReplacement)
        precondition(QuickAccessPageAction.resolve(url: url, existingInput: "\n" + url.absoluteString, hasResults: true, canAnalyze: true) == .keepExisting)
        precondition(QuickAccessPageAction.resolve(url: url, existingInput: "", hasResults: false, canAnalyze: false) == .waitForOperation)
        for (code, expected) in [(-1743, QuickAccessBrowserError.permissionDenied), (-1712, .timeout), (-600, .browserClosed), (-1728, .noPage), (-1708, .unavailable)] {
            precondition(QuickAccessBrowserError.appleEvent(code: code) == expected)
        }

        for (identifier, tabCode, urlCode) in [("com.apple.Safari", UInt32(0x63546162), UInt32(0x7055524C)), ("com.brave.Browser", UInt32(0x61635461), UInt32(0x55524C20))] {
            let target = QuickAccessBrowserTarget(browser: QuickAccessBrowser.resolve(bundleIdentifier: identifier)!, processIdentifier: 12345)
            let event = ActiveBrowserPageReader.makeReadEvent(target: target)
            precondition(event.attributeDescriptor(forKeyword: AEKeyword(keyEventClassAttr))?.typeCodeValue == AEEventClass(kAECoreSuite))
            precondition(event.attributeDescriptor(forKeyword: AEKeyword(keyEventIDAttr))?.typeCodeValue == AEEventID(kAEGetData))
            precondition(event.attributeDescriptor(forKeyword: AEKeyword(keyAddressAttr))?.descriptorType == DescType(typeKernelProcessID))
            let property = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))!
            precondition(property.descriptorType == DescType(typeObjectSpecifier))
            precondition(property.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == urlCode)
            let tab = property.forKeyword(AEKeyword(keyAEContainer))!
            precondition(tab.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == tabCode)
            let window = tab.forKeyword(AEKeyword(keyAEContainer))!
            precondition(window.forKeyword(AEKeyword(keyAEDesiredClass))?.typeCodeValue == AEKeyword(cWindow))
            precondition(window.forKeyword(AEKeyword(keyAEKeyForm))?.enumCodeValue == AEKeyword(formAbsolutePosition))
            precondition(window.forKeyword(AEKeyword(keyAEKeyData))?.int32Value == 1)
            precondition(window.forKeyword(AEKeyword(keyAEContainer))?.descriptorType == DescType(typeNull))
        }

        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            let target = QuickAccessBrowserTarget(browser: QuickAccessBrowser.resolve(bundleIdentifier: "com.apple.Safari")!, processIdentifier: 0)
            do { _ = try await ActiveBrowserPageReader().readPage(from: target); preconditionFailure("Read after cancellation") }
            catch is CancellationError { }
        }
        try await cancelled.value
        print("Browser contracts, URL validation, catalog admission and cancellation passed")
    }
}
''')
            binary = directory / "contract-tests"
            compiled = subprocess.run([
                "swiftc", "-swift-version", "6", "-parse-as-library",
                str(SOURCES / "QuickAccessBrowser.swift"),
                str(SOURCES / "ActiveBrowserPageReader.swift"), str(harness), "-o", str(binary),
            ], cwd=ROOT, capture_output=True, text=True, timeout=120)
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("cancellation passed", result.stdout)

    def test_minimal_automation_entitlement_and_explanation_are_packaged(self):
        with (ROOT / "Resources/ZEUVE.entitlements").open("rb") as stream:
            self.assertEqual(plistlib.load(stream), {"com.apple.security.automation.apple-events": True})
        with (ROOT / "Resources/ZEUVE-Info.plist").open("rb") as stream:
            self.assertIn("pulsas", plistlib.load(stream)["NSAppleEventsUsageDescription"])
        generator = (ROOT / "Scripts/generate_xcode_project.py").read_text()
        self.assertIn("CODE_SIGN_ENTITLEMENTS = Resources/ZEUVE.entitlements", generator)


if __name__ == "__main__":
    unittest.main()
