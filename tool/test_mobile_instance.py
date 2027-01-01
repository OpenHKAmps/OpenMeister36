"""Check mobile window policy and document registration without a device."""

import plistlib
from pathlib import Path
import unittest
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[1]
ANDROID = "{http://schemas.android.com/apk/res/android}"
MIME_TYPES = {
    "application/gm36remote",
    "application/x-gm36memory",
    "application/x-gm36",
    "application/octet-stream",
    "audio/x-syx",
}
DOCUMENT_TYPE = 'com.de.synergetik.GM36Remote.gm36memory'


class MobileInstanceTest(unittest.TestCase):
    def test_android_main_activity(self):
        manifest = ET.parse(ROOT / "android/app/src/main/AndroidManifest.xml")
        (activity,) = manifest.findall("application/activity")
        self.assertEqual(activity.get(ANDROID + "name"), ".MainActivity")
        self.assertEqual(activity.get(ANDROID + "launchMode"), "singleInstance")
        actions = {
            action.get(ANDROID + "name"): intent
            for intent in activity.findall("intent-filter")
            for action in intent.findall("action")
        }
        self.assertIn("android.intent.action.MAIN", actions)
        for action in ("android.intent.action.VIEW", "android.intent.action.SEND"):
            data = actions[action].findall("data")
            types = {item.get(ANDROID + "mimeType") for item in data} - {None}
            self.assertEqual(types, MIME_TYPES)
            if action.endswith(".VIEW"):
                self.assertIn("content", {item.get(ANDROID + "scheme") for item in data})

    def test_ios_single_scene(self):
        info = plistlib.loads((ROOT / "ios/Runner/Info.plist").read_bytes())
        scene = info["UIApplicationSceneManifest"]
        self.assertIs(scene["UIApplicationSupportsMultipleScenes"], False)
        types = [
            name
            for doc in info.get("CFBundleDocumentTypes", [])
            for name in doc.get("LSItemContentTypes", [])
        ]
        self.assertEqual(types, [DOCUMENT_TYPE])


if __name__ == "__main__":
    unittest.main()
