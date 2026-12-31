"""Local DAP Remote installation issuer. No network, device discovery or private key export to a remote."""
from __future__ import annotations

import argparse
import base64
from datetime import datetime, timedelta, timezone
import getpass
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import warnings

from cryptography import x509
from cryptography.exceptions import InvalidSignature, UnsupportedAlgorithm
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID

FORMAT = "DIC1"
DOMAIN = b"DAP-REMOTE-CERT-1"
AUTHORITY = "dap-authority.cer"
PRIVATE = "dap-authority-key.pem"
MAX_DAYS = 1825
DER = serialization.Encoding.DER
SPKI = serialization.PublicFormat.SubjectPublicKeyInfo
ISSUER = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "DAP Remote Offline Authority")])
PROJECT = Path(__file__).resolve().parents[1]


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def bounded(path: Path, maximum: int = 4096) -> bytes:
    require(path.is_file(), "Choose a local file.")
    with path.open("rb") as stream:
        data = stream.read(maximum + 1)
    require(0 < len(data) <= maximum, "Empty or oversized file.")
    return data


def write_new(path: Path, data: bytes) -> None:
    # Exclusive create. A failed command must never overwrite an existing key or certificate.
    with open(path, "xb", opener=lambda name, flags: os.open(name, flags, 0o600)) as stream:
        stream.write(data)


def fingerprint(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def display_id(der: bytes) -> str:
    value = fingerprint(der)[:32].upper()
    return " ".join(value[i:i + 4] for i in range(0, len(value), 4))


def sign_usage(*, authority: bool) -> x509.KeyUsage:
    return x509.KeyUsage(digital_signature=not authority, content_commitment=False,
                         key_encipherment=False, data_encipherment=False, key_agreement=False,
                         key_cert_sign=authority, crl_sign=authority, encipher_only=False, decipher_only=False)


def create_authority(now: datetime) -> tuple[ec.EllipticCurvePrivateKey, x509.Certificate]:
    key = ec.generate_private_key(ec.SECP256R1())
    cert = (x509.CertificateBuilder()
            .subject_name(ISSUER).issuer_name(ISSUER).public_key(key.public_key())
            .serial_number(x509.random_serial_number())
            .not_valid_before(now - timedelta(minutes=5)).not_valid_after(now + timedelta(days=5475))
            .add_extension(x509.BasicConstraints(ca=True, path_length=0), critical=True)
            .add_extension(sign_usage(authority=True), critical=True)
            .sign(key, hashes.SHA256()))
    return key, cert


def outside_project(directory: Path) -> Path:
    directory = directory.expanduser().resolve()
    require(not directory.is_relative_to(PROJECT), "Keep the private issuer directory outside this project.")
    return directory


def initialize(directory: Path, password: bytes, now: datetime) -> x509.Certificate:
    directory = outside_project(directory)
    require(16 <= len(password.decode("utf-8")) and len(password) <= 1023 and password.strip(),
            "Use a unique passphrase of at least 16 characters.")
    key, cert = create_authority(now)
    encrypted = key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                  serialization.BestAvailableEncryption(password))
    directory.mkdir(mode=0o700, parents=True, exist_ok=False)
    write_new(directory / PRIVATE, encrypted)
    write_new(directory / AUTHORITY, cert.public_bytes(DER))
    return cert


def read_root(data: bytes, now: datetime) -> x509.Certificate:
    cert = x509.load_der_x509_certificate(data)
    require(cert.public_bytes(DER) == data and cert.subject == cert.issuer == ISSUER
            and cert.version == x509.Version.v3 and cert.serial_number > 0,
            "Invalid DAP Remote authority.")
    key = cert.public_key()
    require(isinstance(key, ec.EllipticCurvePublicKey) and isinstance(key.curve, ec.SECP256R1)
            and isinstance(cert.signature_hash_algorithm, hashes.SHA256), "Wrong authority key type.")
    require(cert.not_valid_before_utc <= now < cert.not_valid_after_utc,
            "Authority outside its validity period. Check the offline clock.")
    bc = cert.extensions.get_extension_for_class(x509.BasicConstraints)
    ku = cert.extensions.get_extension_for_class(x509.KeyUsage)
    require(len(cert.extensions) == 2 and bc.critical and ku.critical and bc.value.ca
            and bc.value.path_length == 0 and ku.value == sign_usage(authority=True), "Wrong authority profile.")
    cert.verify_directly_issued_by(cert)
    return cert


def read_key(directory: Path, password: bytes, cert: x509.Certificate) -> ec.EllipticCurvePrivateKey:
    data = bounded(outside_project(directory) / PRIVATE)
    require(data.startswith(b"-----BEGIN ENCRYPTED PRIVATE KEY-----"), "An encrypted issuer key is required.")
    try:
        key = serialization.load_pem_private_key(data, password)
    except (ValueError, TypeError) as exc:
        raise ValueError("Could not unlock the issuer key. Check the passphrase and file.") from exc
    require(isinstance(key, ec.EllipticCurvePrivateKey)
            and key.public_key().public_bytes(DER, SPKI) == cert.public_key().public_bytes(DER, SPKI),
            "Issuer key does not match the public certificate.")
    return key


def unique(pairs: list[tuple[str, object]]) -> dict:
    result = dict(pairs)
    require(len(result) == len(pairs), "Duplicate request field.")
    return result


def decoded(value: str, minimum: int, maximum: int) -> bytes:
    data = base64.b64decode(value, validate=True)
    require(minimum <= len(data) <= maximum and base64.b64encode(data).decode("ascii") == value,
            "Invalid request encoding.")
    return data


def check_request(data: bytes, authority: x509.Certificate,
                  trusted_id: str) -> tuple[ec.EllipticCurvePublicKey, bytes]:
    require(1 <= len(data) <= 2048, "Empty or oversized request.")
    request = json.loads(data.decode("utf-8"), object_pairs_hook=unique)
    require(type(request) is dict and set(request) == {"format", "authority", "appKey", "challenge", "proof"}
            and all(type(value) is str for value in request.values()) and request["format"] == FORMAT,
            "Invalid installation request.")
    require(request["authority"] == fingerprint(authority.public_bytes(DER)),
            "Request belongs to another trusted computer.")
    spki = decoded(request["appKey"], 91, 91)
    nonce = decoded(request["challenge"], 32, 32)
    signature = decoded(request["proof"], 8, 72)
    key = serialization.load_der_public_key(spki)
    require(isinstance(key, ec.EllipticCurvePublicKey) and isinstance(key.curve, ec.SECP256R1)
            and key.public_bytes(DER, SPKI) == spki, "Expected a P-256 installation key.")
    key.verify(signature, DOMAIN + nonce + spki, ec.ECDSA(hashes.SHA256()))
    typed = trusted_id.strip().replace(" ", "").replace("-", "")
    require(re.fullmatch("[a-fA-F0-9]{32}", typed) is not None
            and typed.upper() == display_id(spki).replace(" ", ""),
            "Installation ID mismatch. Do not issue a certificate. Check the trusted app and request.")
    return key, nonce


def issue(key: ec.EllipticCurvePrivateKey, root: x509.Certificate, request: bytes,
          trusted_id: str, now: datetime, days: int = MAX_DAYS) -> x509.Certificate:
    require(1 <= days <= MAX_DAYS, "Certificate duration must be 1 to 1825 days.")
    read_root(root.public_bytes(DER), now)
    require(key.public_key().public_bytes(DER, SPKI) == root.public_key().public_bytes(DER, SPKI),
            "Mismatched signing key.")
    client, nonce = check_request(request, root, trusted_id)
    # Bind to this player's outstanding random request, using no hardware identifiers.
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, nonce.hex().upper())])
    result = (x509.CertificateBuilder().subject_name(name).issuer_name(root.subject).public_key(client)
              .serial_number(x509.random_serial_number())
              .not_valid_before(max(root.not_valid_before_utc, now - timedelta(minutes=5)))
              .not_valid_after(min(root.not_valid_after_utc, now + timedelta(days=days)))
              .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
              .add_extension(sign_usage(authority=False), critical=True)
              .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.CLIENT_AUTH]), critical=False)
              .sign(key, hashes.SHA256()))
    result.verify_directly_issued_by(root)
    return result


def password(confirm: bool = False) -> bytes:
    require(sys.stdin.isatty(), "Run from an interactive terminal. Never put a passphrase on a command line.")
    with warnings.catch_warnings():
        warnings.simplefilter("error", getpass.GetPassWarning)
        value = getpass.getpass("Issuer passphrase: ")
        if confirm:
            require(len(value) >= 16 and value.strip() and value == getpass.getpass("Confirm passphrase: "),
                    "Passphrases must match and contain at least 16 characters.")
    return value.encode("utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    create = commands.add_parser("init", help="Create one password-protected offline issuer in a NEW private directory.")
    create.add_argument("directory", type=Path)
    view = commands.add_parser("show", help="Show the trusted authority ID for comparison on the player.")
    view.add_argument("directory", type=Path)
    verify = commands.add_parser("verify", help="Check the portable passphrase, signing key and certificate without issuing anything.")
    verify.add_argument("directory", type=Path)
    sign = commands.add_parser("issue", help="Certify one installation you installed and verified yourself.")
    sign.add_argument("directory", type=Path)
    sign.add_argument("request", type=Path)
    sign.add_argument("output", type=Path, help="A NEW .cer file for Companion")
    sign.add_argument("--days", type=int, default=MAX_DAYS, help="Certificate lifetime, 1–1825 days (default 1825)")
    args = parser.parse_args()
    now = datetime.now(timezone.utc)
    directory = outside_project(args.directory)
    if args.command == "init":
        root = initialize(directory, password(confirm=True), now)
        print("Back up the encrypted issuer key securely. Transfer ONLY dap-authority.cer to the player.")
    else:
        root = read_root(bounded(directory / AUTHORITY), now)
    print("Trusted computer ID:", display_id(root.public_bytes(DER)))
    print("Authority valid until", root.not_valid_after_utc.date(), "UTC")
    if args.command == "verify":
        read_key(directory, password(), root)
        print("Backup verified. The signing key opens and matches the public certificate.")
    if args.command == "issue":
        require(1 <= args.days <= MAX_DAYS, "Certificate duration must be 1 to 1825 days.")
        require(args.output.suffix.lower() == ".cer" and not args.output.exists(), "Choose a new .cer output file.")
        request = bounded(args.request, 2048)
        print("Only continue with a trusted, verified build you installed. A request alone cannot prove the publisher.")
        print("Read the installation ID directly from that Remote app. Never use an ID from a file or message.")
        typed = input("32-character installation ID: ")
        check_request(request, root, typed)
        cert = issue(read_key(directory, password(), root), root, request, typed, now, args.days)
        write_new(args.output, cert.public_bytes(DER))
        print("Installation certificate issued. Valid until", cert.not_valid_after_utc.date(), "UTC")
        print("Import this .cer on the same player. Reopen setup and enter the new eight-digit code.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (InvalidSignature, UnsupportedAlgorithm, x509.ExtensionNotFound, x509.DuplicateExtension):
        sys.exit("Certificate or request verification failed. No certificate issued.")
    except (KeyboardInterrupt, EOFError, getpass.GetPassWarning):
        sys.exit("Cancelled. Use an interactive terminal with hidden password entry.")
    except (ValueError, OSError, RecursionError) as error:
        sys.exit(f"Certificate operation failed. {error}")
