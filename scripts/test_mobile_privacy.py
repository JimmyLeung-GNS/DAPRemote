"""Offline source checks complement the compiled Android manifest check."""

import plistlib
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ANDROID = "{http://schemas.android.com/apk/res/android}"
HOST = ROOT / "android/host-app/src/main"


class MobilePrivacy(unittest.TestCase):
    def test_browser_callback_is_disabled_by_default_and_limited_to_the_exact_return(self):
        if __package__:
            from .check_android_privacy import check_callback
        else:
            from check_android_privacy import check_callback

        source = (ROOT / "phone/android/app/src/main/AndroidManifest.xml").read_text()
        self.assertEqual(source.count("${dapAccountLogin}"), 2)
        for enabled in (True, False):
            with self.subTest(enabled=enabled):
                app = ET.fromstring(source.replace("${dapAccountLogin}", str(enabled).lower())).find("application")
                [entry] = [a for a in app.findall("activity")
                           if a.get(ANDROID + "name") == ".AccountCallbackActivity"]
                check_callback(entry, enabled)
                with self.assertRaises(ValueError):
                    check_callback(entry, not enabled)
                data = entry.find("intent-filter/data")
                data.set(ANDROID + "path", "/")
                with self.assertRaises(ValueError):
                    check_callback(entry, enabled)
                data.set(ANDROID + "path", "/complete")
                ET.SubElement(entry, "intent-filter")
                with self.assertRaises(ValueError):
                    check_callback(entry, enabled)

    def test_no_backup_or_device_transfer_for_private_app_data(self):
        for prefix in ("android/host-app", "android/remote-app", "phone/android/app"):
            with self.subTest(app=prefix):
                main = ROOT / prefix / "src/main"
                app = ET.parse(main / "AndroidManifest.xml").find("application")
                self.assertEqual(app.get(ANDROID + "allowBackup"), "false")
                self.assertEqual(app.get(ANDROID + "dataExtractionRules"), "@xml/no_backups")
                rules = ET.parse(main / "res/xml/no_backups.xml")
                for backup in ("cloud-backup", "device-transfer"):
                    self.assertEqual({item.get("domain") for item in rules.findall(backup + "/exclude")
                                      if item.get("path") == "."},
                                     {"root", "file", "database", "sharedpref", "external"})

    def test_assisted_browsing_is_scoped_to_the_right_source(self):
        for name, package, screenshot in (
            ("apple_music", "com.apple.android.music", "true"),
            ("mango", "com.ibasso.music", "false"),
        ):
            with self.subTest(source=name):
                rule = ET.parse(HOST / f"res/xml/{name}_accessibility.xml").getroot()
                self.assertEqual(rule.get(ANDROID + "packageNames"), package)
                self.assertEqual(rule.get(ANDROID + "canTakeScreenshot", "false"), screenshot)
                self.assertEqual(rule.get(ANDROID + "canRequestFilterKeyEvents", "false"), "false")

    def test_apple_targets_do_not_opt_into_document_sharing_or_arbitrary_loads(self):
        for folder in ("phone/ios/Runner", "phone/ios/LyricsLive", "apple/DXRemote",
                       "apple/DXRemoteWatch", "apple/DXWatchLauncher"):
            with self.subTest(app=folder):
                info = plistlib.loads((ROOT / folder / "Info.plist").read_bytes())
                self.assertFalse(info.get("UIFileSharingEnabled"))
                self.assertFalse(info.get("NSAppTransportSecurity", {}).get("NSAllowsArbitraryLoads"))


if __name__ == "__main__":
    unittest.main()
