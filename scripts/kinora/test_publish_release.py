import unittest

import publish_release as publish


def apk(abi, code=161, **changes):
    return {
        "package": publish.PACKAGE,
        "versionCode": code,
        "versionName": "2.26.0",
        "abis": [abi],
        "certificates": {publish.CERT_SHA256},
        "size": 10,
        "sha256": "a" * 64,
        **changes,
    }


def manifest(phone=None, tv=None, latest=None):
    apks = {"arm64-v8a": phone or apk("arm64-v8a"), "armeabi-v7a": tv or apk("armeabi-v7a")}
    return publish.build_manifest(apks, {"es": "a", "en": "b"}, "t1", latest)


class PublishReleaseTest(unittest.TestCase):
    def test_same_version_code(self):
        result = manifest()
        self.assertEqual(result["versionCode"], 161)
        self.assertNotIn("versionCode", result["apks"]["arm64-v8a"])
        self.assertEqual(
            result["apks"]["armeabi-v7a"]["url"],
            "https://github.com/martinpvz/plezy/releases/download/t1/kinora-tv.apk",
        )

    def test_split_per_abi_codes_are_kept_per_apk(self):
        result = manifest(apk("arm64-v8a", 2161), apk("armeabi-v7a", 1161))
        self.assertEqual(result["versionCode"], 161)
        self.assertEqual(result["apks"]["arm64-v8a"]["versionCode"], 2161)
        self.assertEqual(result["apks"]["armeabi-v7a"]["versionCode"], 1161)

    def test_rejects(self):
        for bad in (
            {"tv": apk("armeabi-v7a", 162)},
            {"phone": apk("arm64-v8a", package="com.example")},
            {"phone": apk("arm64-v8a", abis=["arm64-v8a", "armeabi-v7a"])},
            {"phone": apk("arm64-v8a", certificates={"b" * 64})},
            {"latest": {"versionCode": 161, "apks": {}}},
            {"latest": {"versionCode": 160, "apks": {"arm64-v8a": {"versionCode": 2160}}}},
        ):
            with self.subTest(bad), self.assertRaises(publish.PublishError):
                manifest(**bad)

    def test_parses_the_tools_output(self):
        badging = "package: name='com.kinora.app' versionCode='160' versionName='2.26.0' x='1'\nnative-code: 'armeabi-v7a'\n"
        self.assertEqual(publish.parse_badging(badging)["abis"], ["armeabi-v7a"])
        self.assertEqual(publish.certificates(f"Signer #1 certificate SHA-256 digest: {'c' * 64}\n"), {"c" * 64})


if __name__ == "__main__":
    unittest.main()
