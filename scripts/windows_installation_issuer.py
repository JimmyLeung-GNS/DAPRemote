"""Create, use or back up a DAP Remote issuer protected by the current Windows account."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import getpass
import os
from pathlib import Path
import secrets
import sys
from tempfile import TemporaryDirectory

if __package__:
    from . import installation_certificates as certs
else:
    import installation_certificates as certs

if os.name == "nt":
    try:
        import ntsecuritycon
        import pywintypes
        import win32api
        import win32crypt
        import win32file
        import win32security as security
    except ImportError:
        win32crypt = None
else:
    win32crypt = None

WRAP = "dap-passphrase.dpapi"
DESCRIPTION = "DAP Remote offline installation issuer v1"
UI_FORBIDDEN = 1  # CRYPTPROTECT_UI_FORBIDDEN. Never use CRYPTPROTECT_LOCAL_MACHINE.


def check_windows():
    certs.require(win32crypt is not None, "Use Windows with pywin32 installed for account protection.")


def private_path(path: Path) -> Path:
    check_windows()
    def require_local(folder: Path):
        certs.require(not str(folder).startswith("\\\\") and win32file.GetDriveType(folder.anchor) in
                      (win32file.DRIVE_FIXED, win32file.DRIVE_REMOVABLE), "Choose a private local disk.")

    # Reject network paths before resolving them. Also check the target of a local junction.
    require_local(path.expanduser().absolute())
    resolved = certs.outside_project(path)
    require_local(resolved)
    return resolved


def _account_sid():
    token = security.OpenProcessToken(win32api.GetCurrentProcess(), ntsecuritycon.TOKEN_QUERY)
    try:
        return security.GetTokenInformation(token, security.TokenUser)[0]
    finally:
        token.Close()


def _private_folder(path: Path):
    sid = _account_sid()
    # A protected DACL. Only this Windows account has an allow entry, inherited by the files.
    descriptor = "D:P(A;OICI;FA;;;" + security.ConvertSidToStringSid(sid) + ")"
    attrs = security.SECURITY_ATTRIBUTES()
    attrs.SECURITY_DESCRIPTOR = security.ConvertStringSecurityDescriptorToSecurityDescriptor(
        descriptor, security.SDDL_REVISION_1)
    win32file.CreateDirectory(str(path), attrs)
    acl = security.GetFileSecurity(str(path), security.DACL_SECURITY_INFORMATION).GetSecurityDescriptorDacl()
    inherit = security.OBJECT_INHERIT_ACE | security.CONTAINER_INHERIT_ACE
    certs.require(acl is not None and acl.GetAceCount() == 1 and acl.GetAce(0)[2] == sid
                  and acl.GetAce(0)[0] == (security.ACCESS_ALLOWED_ACE_TYPE, inherit)
                  and acl.GetAce(0)[1] == ntsecuritycon.FILE_ALL_ACCESS,
                  "The folder does not have private permissions. Use a private local NTFS disk.")


def _unseal(data: bytes) -> bytes:
    check_windows()
    try:
        description, secret = win32crypt.CryptUnprotectData(data, None, None, None, UI_FORBIDDEN)
    except pywintypes.error:
        raise ValueError("Cannot open this Windows issuer. Use the original Windows account or a backup.") from None
    certs.require(description == DESCRIPTION and len(secret) == 64, "Wrong Windows issuer data.")
    return secret


def unlock(directory: Path, root):
    directory = private_path(directory)
    return certs.read_key(directory, _unseal(certs.bounded(directory / WRAP)), root)


def _store(directory: Path, key, root, passphrase: bytes, now: datetime, wrapped: bytes | None):
    check_windows()
    directory = private_path(directory)
    certs.require(not directory.exists(),
                  "Choose a new local folder outside the project and cloud storage.")
    certs.require(16 <= len(passphrase.decode("utf-8")) and len(passphrase) <= 1023 and passphrase.strip(),
                  "Use a unique passphrase of at least 16 characters.")
    serialized = key.private_bytes(certs.serialization.Encoding.PEM, certs.serialization.PrivateFormat.PKCS8,
                                   certs.serialization.BestAvailableEncryption(passphrase))
    directory.parent.mkdir(exist_ok=True, parents=True)
    # Failures must not replace an issuer or publish a partially written backup.
    with TemporaryDirectory(dir=directory.parent) as stage:
        new = Path(stage) / "issuer"
        _private_folder(new)
        if wrapped is not None:
            certs.write_new(new / WRAP, wrapped)
        certs.write_new(new / certs.PRIVATE, serialized)
        certs.write_new(new / certs.AUTHORITY, root.public_bytes(certs.DER))
        check = certs.read_root(certs.bounded(new / certs.AUTHORITY), now)
        if wrapped is not None:
            unlock(new, check)
        else:
            certs.read_key(new, passphrase, check)
        new.rename(directory)  # On Windows this fails if a target appears during creation.
    return root


def initialize(directory: Path, now: datetime):
    check_windows()
    password = secrets.token_hex(32).encode("ascii")
    wrapped = win32crypt.CryptProtectData(password, DESCRIPTION, None, None, None, UI_FORBIDDEN)
    key, root = certs.create_authority(now)
    return _store(directory, key, root, password, now, wrapped)


def backup(directory: Path, destination: Path, password: bytes, now: datetime):
    directory, destination = map(private_path, (directory, destination))
    certs.require(not destination.is_relative_to(directory), "Save the backup separately from the Windows issuer.")
    root = certs.read_root(certs.bounded(directory / certs.AUTHORITY), now)
    return _store(destination, unlock(directory, root), root, password, now, None)


def issue(directory: Path, request: bytes, identity: str, now: datetime, days: int = certs.MAX_DAYS):
    directory = private_path(directory)
    root = certs.read_root(certs.bounded(directory / certs.AUTHORITY), now)
    certs.require(1 <= days <= certs.MAX_DAYS, "Certificate duration must be 1 to 1825 days.")
    certs.check_request(request, root, identity)
    return certs.issue(unlock(directory, root), root, request, identity, now, days)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    create = commands.add_parser("init", help="Create a NEW issuer in a private local folder.")
    create.add_argument("directory", type=Path)
    sign = commands.add_parser("issue", help="Sign one verified installation using the current Windows account.")
    sign.add_argument("directory", type=Path)
    sign.add_argument("request", type=Path)
    sign.add_argument("output", type=Path)
    sign.add_argument("--days", type=int, default=certs.MAX_DAYS)
    copy = commands.add_parser("backup", help="Make a portable passphrase-protected copy in a NEW folder.")
    copy.add_argument("directory", type=Path)
    copy.add_argument("destination", type=Path)
    args = parser.parse_args()
    check_windows()
    now = datetime.now(timezone.utc)
    directory = private_path(args.directory)
    if args.command == "init":
        root = initialize(directory, now)
        print("Any program running as this Windows user could issue certificates. Make a secure portable backup.")
        print("Transfer only dap-authority.cer to Companion.")
    elif args.command == "backup":
        root = backup(directory, args.destination, certs.password(confirm=True), now)
        print("Backup verified. Secure it and keep its passphrase separately.")
    else:
        root = certs.read_root(certs.bounded(directory / certs.AUTHORITY), now)
    print("Trusted computer ID:", certs.display_id(root.public_bytes(certs.DER)))
    if args.command == "issue":
        certs.require(sys.stdin.isatty(), "Enter the installation ID in an interactive terminal.")
        certs.require(args.output.suffix.lower() == ".cer" and not args.output.exists(), "Use a new .cer file.")
        request = certs.bounded(args.request, 2048)
        print("Only trust a verified build you installed. Read the ID directly from that Remote app.")
        identity = input("32-character installation ID: ")
        leaf = issue(directory, request, identity, datetime.now(timezone.utc), args.days)
        certs.write_new(args.output, leaf.public_bytes(certs.DER))
        print("Installation certificate issued. Valid until", leaf.not_valid_after_utc.date(), "UTC")
        print("Import on the same player. Reopen setup for the eight-digit approval.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (KeyboardInterrupt, EOFError, getpass.GetPassWarning):
        sys.exit("Cancelled. Use an interactive terminal with hidden password entry.")
    except (ValueError, OSError, RecursionError, certs.InvalidSignature, certs.UnsupportedAlgorithm,
            certs.x509.ExtensionNotFound, certs.x509.DuplicateExtension) as error:
        sys.exit(f"Certificate operation failed. {error}")
    except Exception:
        sys.exit("Windows operation failed. Check account access, available space and folder permissions.")
