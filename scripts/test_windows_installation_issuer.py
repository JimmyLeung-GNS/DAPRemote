"""Disposable Windows account protection, enrollment and portable recovery tests."""
import base64
from contextlib import redirect_stdout
from datetime import datetime, timezone
from io import StringIO
import json
from pathlib import Path
import secrets
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

if __package__:
    from . import windows_installation_issuer as win
else:
    import windows_installation_issuer as win

certs = win.certs


class MissingDependency(unittest.TestCase):
    def test_no_plaintext_fallback(self):
        with patch.object(win, "win32crypt", None), self.assertRaises(ValueError):
            win.check_windows()


@unittest.skipIf(win.win32crypt is None, "Needs Windows with pywin32")
class WindowsIssuer(unittest.TestCase):
    def setUp(self):
        work = certs.PROJECT / "work"
        work.mkdir(exist_ok=True)
        temp = TemporaryDirectory(dir=work)
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        project = patch.object(certs, "PROJECT", self.home / "project")
        project.start()
        self.addCleanup(project.stop)
        self.directory = self.home / "test-issuer"
        self.now = datetime.now(timezone.utc)
        self.password = secrets.token_hex(30).encode("ascii")
        self.root = win.initialize(self.directory, self.now)

    def test_account_only_and_no_overwrite(self):
        sid = win._account_sid()
        for path in [self.directory, *self.directory.iterdir()]:
            acl = win.security.GetFileSecurity(str(path), win.security.DACL_SECURITY_INFORMATION)
            rules = acl.GetSecurityDescriptorDacl()
            self.assertEqual(1, rules.GetAceCount())
            self.assertEqual(sid, rules.GetAce(0)[2])
        with self.assertRaises(ValueError):
            win.initialize(self.directory, self.now)
        with self.assertRaises(ValueError):
            win.initialize(certs.PROJECT / "new", self.now)
        with self.assertRaises(ValueError):
            win.private_path(Path(r"\\example.invalid\test\issuer"))
        with self.assertRaises(ValueError):
            win.backup(self.directory, self.directory / "copy", self.password, self.now)
        self.assertEqual(win.unlock(self.directory, self.root).public_key(), self.root.public_key())
        self.assertTrue((self.directory / certs.PRIVATE).read_bytes().startswith(b"-----BEGIN ENCRYPTED"))

    def test_bad_wrapper_and_mismatched_keys_fail_closed(self):
        wrapper = self.directory / win.WRAP
        with self.assertRaises(ValueError):
            win.unlock(self.directory, certs.create_authority(self.now)[1])
        wrapper.write_bytes(b"not a DPAPI blob")
        with self.assertRaises(ValueError):
            win.unlock(self.directory, self.root)
        wrapper.unlink()
        with self.assertRaises(ValueError):
            win.unlock(self.directory, self.root)

    def test_failure_during_protection_never_publishes_a_partial_issuer(self):
        target = self.home / "incomplete"
        with patch.object(win, "_unseal", side_effect=ValueError), self.assertRaises(ValueError):
            win.initialize(target, self.now)
        self.assertFalse(target.exists())

    def test_portable_backup_has_same_identity_and_a_new_password(self):
        destination = self.home / "backup"
        with self.assertRaises(ValueError):
            win.backup(self.directory, destination, b"short", self.now)
        result = win.backup(self.directory, destination, self.password, self.now)
        self.assertEqual(self.root, result)
        self.assertSetEqual({certs.PRIVATE, certs.AUTHORITY}, {p.name for p in destination.iterdir()})
        self.assertEqual(certs.read_key(destination, self.password, result).public_key(), self.root.public_key())
        old = win._unseal((self.directory / win.WRAP).read_bytes())
        with self.assertRaises(ValueError):
            certs.read_key(destination, old, result)
        with self.assertRaises(ValueError):
            win.backup(self.directory, destination, self.password, self.now)

    def test_issue_verified_installation_and_no_secret_output(self):
        app = certs.ec.generate_private_key(certs.ec.SECP256R1())
        key = app.public_key().public_bytes(certs.DER, certs.SPKI)
        nonce = secrets.token_bytes(32)
        proof = app.sign(certs.DOMAIN + nonce + key, certs.ec.ECDSA(certs.hashes.SHA256()))
        request = json.dumps(dict(format=certs.FORMAT, authority=certs.fingerprint(self.root.public_bytes(certs.DER)),
                                 appKey=base64.b64encode(key).decode(), challenge=base64.b64encode(nonce).decode(),
                                 proof=base64.b64encode(proof).decode())).encode()
        with patch.object(win, "unlock", side_effect=AssertionError), self.assertRaises(ValueError):
            win.issue(self.directory, request, "wrong", self.now)
        identity = certs.display_id(key)
        source, destination = self.home / "request.json", self.home / "test.cer"
        source.write_bytes(request)
        args = ["win", "issue", str(self.directory), str(source), str(destination)]
        output = StringIO()
        with patch("socket.socket", side_effect=AssertionError), patch.object(sys, "argv", args), \
                patch.object(sys.stdin, "isatty", return_value=True), patch("builtins.input", return_value=identity), \
                redirect_stdout(output):
            self.assertEqual(0, win.main())
            with self.assertRaises(ValueError):
                win.main()
        self.assertNotIn(identity, output.getvalue())
        self.assertNotIn(win._unseal((self.directory / win.WRAP).read_bytes()).decode(), output.getvalue())
        leaf = certs.x509.load_der_x509_certificate(destination.read_bytes())
        leaf.verify_directly_issued_by(self.root)
        self.assertEqual(app.public_key(), leaf.public_key())


if __name__ == "__main__":
    unittest.main()
