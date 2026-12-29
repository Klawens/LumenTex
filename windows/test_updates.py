import unittest
import services


def release(version, platform="Windows-x64"):
    name = f"LumenTex-{version}-{platform}.zip"
    url = f"{services.REPO}/releases/download/v{version}/{name}"
    return dict(tag_name="v"+version, draft=False, prerelease=False,
                assets=[dict(name=name, browser_download_url=url)])


class UpdateTests(unittest.TestCase):
    def test_skip_mac_and_preview(self):
        items = [release("3.0.2", "macOS-arm64"), release("3.0.1"),
                 dict(release("3.1.0"), prerelease=True), dict(release("3.2.0"), draft=True)]
        self.assertIsNone(services.windows_update(items))

    def test_select_highest_windows_version(self):
        items = [release("3.2.0", "macOS-arm64"), release("3.1.10"), release("3.1.9")]
        self.assertEqual(services.windows_update(items)[0], "v3.1.10")
        items[1]["assets"][0]["browser_download_url"] = "https://example.invalid"
        self.assertEqual(services.windows_update(items)[0], "v3.1.9")
