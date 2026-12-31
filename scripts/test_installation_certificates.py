"""Offline issuer tests. Only temporary, randomly generated keys are used."""
import base64
from contextlib import redirect_stdout
from datetime import datetime, timedelta, timezone
from io import StringIO
import json
import os
from pathlib import Path
import secrets
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives import hashes, serialization

if __package__:
    from . import installation_certificates as issuer
else:
    import installation_certificates as issuer


def encoded(value):
    return base64.b64encode(value).decode("ascii")


class Certificates(unittest.TestCase):
    def setUp(self):
        # Keep test material in a private temporary folder under ignored work/.
        work = issuer.PROJECT / "work"
        work.mkdir(exist_ok=True)
        temp = TemporaryDirectory(dir=work)
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        project = patch.object(issuer, "PROJECT", self.folder / "project")
        project.start()
        self.addCleanup(project.stop)
        self.directory = self.folder / "issuer"
        self.password = secrets.token_hex(24)
        self.now = datetime.now(timezone.utc).replace(microsecond=0)
        self.key, self.root = issuer.create_authority(self.now)
        self.app = ec.generate_private_key(ec.SECP256R1())
        self.spki = self.app.public_key().public_bytes(issuer.DER, issuer.SPKI)
        self.nonce = secrets.token_bytes(32)
        self.identity = issuer.display_id(self.spki)
        self.request = self.signed_request(self.root)

    def signed_request(self, root):
        signature = self.app.sign(issuer.DOMAIN + self.nonce + self.spki, ec.ECDSA(hashes.SHA256()))
        return dict(format="DIC1", authority=issuer.fingerprint(root.public_bytes(issuer.DER)),
                    appKey=encoded(self.spki), challenge=encoded(self.nonce), proof=encoded(signature))

    def issue(self, days=180):
        return issuer.issue(self.key, self.root, json.dumps(self.request).encode(), self.identity, self.now, days)

    def test_shared_jvm_and_swift_fixture_is_a_valid_offline_request(self):
        path = Path(__file__).resolve().parents[1] / "protocol/fixtures/certificates/installation.json"
        data = json.loads(path.read_text(encoding="utf-8"))
        root = issuer.read_root(base64.b64decode(data["root"]),
                                datetime.fromtimestamp(int(data["checkedAt"]) / 1000, timezone.utc))
        verified, nonce = issuer.check_request(json.dumps({k: data[k] for k in self.request}).encode(),
                                               root, data["installationID"])
        leaf = issuer.x509.load_der_x509_certificate(base64.b64decode(data["leaf"]))
        leaf.verify_directly_issued_by(root)
        self.assertEqual(nonce.hex().upper(), data["subject"])
        self.assertEqual(verified.public_numbers(), leaf.public_key().public_numbers())

    def test_strict_signing_profile_and_expiry(self):
        cert = self.issue()
        cert.verify_directly_issued_by(self.root)
        self.assertEqual(self.app.public_key().public_numbers(), cert.public_key().public_numbers())
        self.assertFalse(cert.extensions.get_extension_for_class(issuer.x509.BasicConstraints).value.ca)
        self.assertEqual(issuer.sign_usage(authority=False),
                         cert.extensions.get_extension_for_class(issuer.x509.KeyUsage).value)
        self.assertEqual(cert.subject.rfc4514_string(), "CN=" + self.nonce.hex().upper())
        self.assertEqual(cert.not_valid_after_utc, self.now + timedelta(days=180))
        for days in (0, -1, issuer.MAX_DAYS + 1):
            with self.assertRaises(ValueError):
                self.issue(days)
        for now in (self.now - timedelta(minutes=6), self.root.not_valid_after_utc):
            with self.assertRaises(ValueError):
                issuer.read_root(self.root.public_bytes(issuer.DER), now)
        late = self.root.not_valid_after_utc - timedelta(days=1)
        short = issuer.issue(self.key, self.root, json.dumps(self.request).encode(), self.identity, late)
        self.assertEqual(short.not_valid_after_utc, self.root.not_valid_after_utc)
        with self.assertRaises(ValueError):
            issuer.issue(self.app, self.root, json.dumps(self.request).encode(), self.identity, self.now)

    def test_cancelled_wrong_or_unverified_input_cannot_issue(self):
        request = json.dumps(self.request).encode()
        for typed in ("", self.identity[:-1], "Z" * 32, "0" * 32, issuer.display_id(self.root.public_bytes(issuer.DER))):
            with self.assertRaisesRegex(ValueError, "Installation ID mismatch"):
                issuer.check_request(request, self.root, typed)
        issuer.check_request(request, self.root, self.identity.lower().replace(" ", "-"))
        modified = [
            {"format": "DIC0"}, {"authority": "0" * 64}, {"challenge": encoded(secrets.token_bytes(32))},
            {"proof": encoded(self.app.sign(self.spki, ec.ECDSA(hashes.SHA256())))},
            {"appKey": encoded(self.key.public_key().public_bytes(issuer.DER, issuer.SPKI))},
            {"appKey": self.request["appKey"].strip("=")}, {"appKey": True}, {"appKey": ["x"]},
            {"challenge": encoded(secrets.token_bytes(31))}, {"extra": "field"}, {"proof": " "},
            {"proof": self.request["proof"] + "\n"}, {"proof": encoded(secrets.token_bytes(73))},
        ]
        bad = [json.dumps({**self.request, **change}).encode() for change in modified]
        bad += [b'{"format":"DIC1",' + request[1:], b"{}", b"[]", b"", b"x" * 2049, b"\xff", request + b"{}"]
        for candidate in bad:
            with self.assertRaises((ValueError, InvalidSignature)):
                issuer.check_request(candidate, self.root, self.identity)

    def test_directory_key_encryption_and_file_replacement_policy(self):
        with self.assertRaises(ValueError):
            issuer.initialize(issuer.PROJECT / "key", self.password.encode(), self.now)
        for bad in (b"short", b" " * 20, b"x" * 1024):
            with self.assertRaises(ValueError):
                issuer.initialize(self.directory, bad, self.now)
        root = issuer.initialize(self.directory, self.password.encode(), self.now)
        path = self.directory / issuer.PRIVATE
        before = path.read_bytes()
        self.assertTrue(before.startswith(b"-----BEGIN ENCRYPTED PRIVATE KEY-----"))
        if os.name != "nt":
            self.assertEqual(path.stat().st_mode & 0o077, 0)
        with self.assertRaises(ValueError):
            issuer.read_key(self.directory, secrets.token_bytes(32), root)
        with self.assertRaises(ValueError):
            issuer.read_key(self.directory, self.password.encode(), self.root)
        with self.assertRaises(TypeError):
            serialization.load_pem_private_key(before, None)
        with self.assertRaises(FileExistsError):
            issuer.initialize(self.directory, self.password.encode(), self.now)
        self.assertEqual(before, path.read_bytes())
        with self.assertRaises(FileExistsError):
            issuer.write_new(path, b"test")
        self.assertEqual(before, path.read_bytes())
        path.write_bytes(b"x" * 4097)
        with self.assertRaises(ValueError):
            issuer.bounded(path)

    def test_verify_portable_key_read_only_and_offline(self):
        root = issuer.initialize(self.directory, self.password.encode(), self.now)
        def files():
            return {f.name: (f.stat().st_mtime_ns, f.read_bytes()) for f in self.directory.iterdir()}

        def verify(password):
            out = StringIO()
            with patch.object(sys, "argv", ["issuer", "verify", str(self.directory)]), \
                    patch.object(sys.stdin, "isatty", return_value=True), \
                    patch.object(issuer.getpass, "getpass", return_value=password), \
                    patch("socket.socket", side_effect=AssertionError), \
                    patch.object(issuer, "issue", side_effect=AssertionError), \
                    redirect_stdout(out):
                try:
                    self.assertEqual(issuer.main(), 0)
                finally:
                    self.assertNotIn(password, out.getvalue())
            return out.getvalue()

        before = files()
        self.assertIn("Backup verified", verify(self.password))
        with self.assertRaisesRegex(ValueError, "Could not unlock"):
            verify(self.password + "wrong")
        self.assertEqual(before, files())
        other = issuer.create_authority(self.now)[1]
        self.assertNotEqual(root, other)
        (self.directory / issuer.AUTHORITY).write_bytes(other.public_bytes(issuer.DER))
        with self.assertRaisesRegex(ValueError, "does not match"):
            verify(self.password)

    def test_cli_end_to_end_without_network_and_reject_before_unlock(self):
        def run(command, *args, typed="", passwords=()):
            output = StringIO()
            argv = ["issuer", command, str(self.directory), *map(str, args)]
            with patch.object(sys, "argv", argv), patch.object(sys.stdin, "isatty", return_value=True), \
                    patch.object(issuer.getpass, "getpass", side_effect=passwords), \
                    patch("builtins.input", return_value=typed), redirect_stdout(output):
                self.assertEqual(issuer.main(), 0)
            self.assertNotIn(self.password, output.getvalue())
            self.assertNotIn(self.identity, output.getvalue())
            return output.getvalue()

        with patch("socket.socket", side_effect=AssertionError("network access")):
            with self.assertRaises(ValueError):
                run("init", passwords=[self.password, self.password + "x"])
            self.assertFalse(self.directory.exists())
            output = run("init", passwords=[self.password, self.password])
            root = issuer.read_root((self.directory / issuer.AUTHORITY).read_bytes(), datetime.now(timezone.utc))
            self.assertIn(issuer.display_id(root.public_bytes(issuer.DER)), output)
            self.assertIn(issuer.display_id(root.public_bytes(issuer.DER)), run("show"))
            request = self.folder / "request.json"
            request.write_text(json.dumps(self.signed_request(root)), encoding="utf-8")
            result = self.folder / "remote.cer"
            with self.assertRaisesRegex(ValueError, "Installation ID mismatch"):
                run("issue", request, result, typed="F" * 32)
            self.assertFalse(result.exists())
            with self.assertRaisesRegex(ValueError, "unlock"):
                run("issue", request, result, typed=self.identity, passwords=[self.password + "x"])
            self.assertFalse(result.exists())
            self.assertIn("certificate issued", run("issue", request, result, "--days", 30,
                                                    typed=self.identity, passwords=[self.password]))
            before = result.read_bytes()
            cert = issuer.x509.load_der_x509_certificate(before)
            cert.verify_directly_issued_by(root)
            self.assertEqual(cert.public_key().public_numbers(), self.app.public_key().public_numbers())
            with self.assertRaisesRegex(ValueError, "new .cer"):
                run("issue", request, result)
            self.assertEqual(before, result.read_bytes())

    def test_password_never_falls_back_to_visible_or_redirected_input(self):
        with patch.object(sys.stdin, "isatty", return_value=False), \
                patch.object(issuer.getpass, "getpass", side_effect=AssertionError("unexpected prompt")):
            with self.assertRaisesRegex(ValueError, "interactive terminal"):
                issuer.password()


if __name__ == "__main__":
    unittest.main()
