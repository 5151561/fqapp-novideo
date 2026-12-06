"""APK signature classification, with external SDK commands isolated."""
import argparse
import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest
from unittest import mock
import zipfile


ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("apk_verifier", ROOT / "scripts/verify_android_apk.py")
verifier = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(verifier)
MISSING_MANIFEST = "DOES NOT VERIFY\nERROR: Missing META-INF/MANIFEST.MF\n"


class SignatureClassificationTest(unittest.TestCase):
    def run_verifier(self, output=MISSING_MANIFEST, material=None, extra_entries=()):
        with tempfile.TemporaryDirectory(prefix="fqapp-apk-signature-") as temporary:
            root = Path(temporary)
            apk = root / "fixture.apk"
            verify_abi = "arm64-v8a"
            required = verifier.REQUIRED_LIBRARIES_BY_ABI[verify_abi]
            with zipfile.ZipFile(apk, "w") as archive:
                for name in [*required, *extra_entries]:
                    archive.writestr(name, b"native fixture; ELF checker is isolated")
                if material == "v1":
                    archive.writestr("META-INF/CERT.SF", b"broken signature fixture")
            if material == "v2":
                raw = apk.read_bytes()
                with zipfile.ZipFile(apk) as archive:
                    central = archive.start_dir
                # Even an invalid block must not be treated as unsigned.
                block = struct.pack("<Q", 24) * 2 + b"APK Sig Block 42"
                raw = bytearray(raw[:central] + block + raw[central:])
                struct.pack_into("<I", raw, len(raw) - 22 + 16, central + len(block))
                apk.write_bytes(raw)
            tools = root / "tools"
            (tools / "lib").mkdir(parents=True)
            (tools / "lib/apksigner.jar").touch()
            report_dir = root / "report"
            report_dir.mkdir()
            args = argparse.Namespace(apk=str(apk), build_tools=str(tools),
                                      abi=verify_abi,
                                      allow_unsigned=True, expected_signer_sha256=None,
                                      expected_version_name=None)
            report = {"checks": {}}

            def command(_arguments, _directory, name, **_kwargs):
                if name == "apksigner.log":
                    return output
                if name == "aapt-badging.log":
                    return "package: name='com.fqapp.fqapp' versionCode='127' versionName='1.0.122'\n"
                return "fixture SDK command succeeded\n"

            with mock.patch.object(verifier, "executable", return_value="fixture-tool"), \
                    mock.patch.object(verifier, "run_logged", side_effect=command):
                verifier.verify(args, report_dir, report)
            return report

    def test_gradle_unsigned_missing_manifest_is_recognized(self):
        report = self.run_verifier()
        self.assertEqual(report["status"], "passed")
        self.assertFalse(report["signature"]["signed"])

    def test_arm64_is_the_only_supported_abi(self):
        self.assertEqual(sorted(verifier.REQUIRED_LIBRARIES_BY_ABI), ["arm64-v8a"])
        report = self.run_verifier()
        self.assertEqual(report["abi"], "arm64-v8a")

    def test_removed_media_libraries_are_not_required(self):
        required = verifier.REQUIRED_LIBRARIES_BY_ABI["arm64-v8a"]
        self.assertEqual(required, {
            "lib/arm64-v8a/libfqapi_core.so",
            "lib/arm64-v8a/libflutter.so",
            "lib/arm64-v8a/libapp.so",
        })

    def test_libraries_for_another_abi_are_rejected(self):
        # The APK ships arm64-v8a only: a second ABI directory means the
        # abiFilters pin was lost and must fail instead of shipping.
        for other in ["armeabi-v7a", "x86_64"]:
            with self.subTest(abi=other), self.assertRaises(verifier.VerificationError):
                self.run_verifier(extra_entries=[f"lib/{other}/libfqapi_core.so"])

    def test_missing_manifest_does_not_hide_broken_v1_signature(self):
        with self.assertRaises(verifier.VerificationError):
            self.run_verifier(material="v1")

    def test_missing_manifest_does_not_hide_broken_signing_block(self):
        with self.assertRaises(verifier.VerificationError):
            self.run_verifier(material="v2")

    def test_unknown_diagnostics_do_not_mean_unsigned(self):
        for output in ["", "DOES NOT VERIFY\nERROR: digest mismatch\n",
                       MISSING_MANIFEST + "ERROR: malformed signing block\n"]:
            with self.subTest(output=output), self.assertRaises(verifier.VerificationError):
                self.run_verifier(output=output)


if __name__ == "__main__":
    unittest.main()
