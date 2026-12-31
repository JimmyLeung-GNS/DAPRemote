"""Pack Google's public Android attestation status snapshot. No network or device access."""
import argparse
import datetime
import json
from pathlib import Path
import re


def compile_status(source: bytes, day: str) -> str:
    if datetime.date.fromisoformat(day).isoformat() != day:
        raise ValueError("Use a UTC date in YYYY-MM-DD format")
    def unique(pairs):
        result = dict(pairs)
        if len(result) != len(pairs):
            raise ValueError("Ambiguous duplicate JSON member")
        return result
    entries = json.loads(source, object_pairs_hook=unique)["entries"]
    if not isinstance(entries, dict) or not entries:
        raise ValueError("Empty status list")
    serials = set()
    for raw, value in entries.items():
        if not re.fullmatch("[0-9a-f]{1,64}", raw) or not isinstance(value, dict) or \
                value.get("status") not in ("SUSPENDED", "REVOKED"):
            raise ValueError("Unsupported status entry")
        serial = format(int(raw, 16), "x")
        if serial in serials:
            raise ValueError("Duplicate certificate serial")
        serials.add(serial)
    return "\n".join([day, str(len(serials)), *sorted(serials)]) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("json", type=Path, help="Verified HTTPS response from https://android.googleapis.com/attestation/status")
    parser.add_argument("date", help="UTC date of the response, YYYY-MM-DD")
    parser.add_argument("output", type=Path, help="New file, review before replacing the packaged snapshot")
    args = parser.parse_args()
    data = compile_status(args.json.read_bytes(), args.date)
    with args.output.open("x", encoding="ascii", newline="\n") as stream:
        stream.write(data)
