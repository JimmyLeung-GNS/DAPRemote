"""Strict pre-bonded central on one private radio. No advertising or outgoing pairing allowed."""

from bond_policy import Gate as Base, check, integer, fingerprint, GuardError
import time

SERVICE = bytes.fromhex("e7e010004a764b539c8fc7a12b00d340")[::-1]


class CentralGuard(Base):
    def __init__(self, *args, relay=False):
        super().__init__(*args)
        self.relay = relay
        if relay:
            from bounded_att import Limit

            self.bound = Limit()
        self.scanning = False
        self.scan_configured = False
        self.matches = {}
        self.destination = None
        self.encryption_requested = False
        self.protected = False
        self.encryption_ok = False
        self.applicationWrites = 0
        self.continuation = 0

    def request(self, p):
        check(len(p) >= 4, "Short packet")
        if p[0] == 2:
            # HCI ACL fragmentation. No SMP traffic may originate on this link.
            super().request(p)
            start = (integer(p[1:3]) >> 12) & 3
            if start == 1:
                check(self.continuation >= len(p) - 5 > 0, "Unexpected continuation")
                self.continuation -= len(p) - 5
            else:
                check(
                    start in (0, 2) and self.continuation == 0 and len(p) >= 9, "Unexpected payload"
                )
                channel = integer(p[7:9])
                check(channel in (4, 5), "Only ATT and LE signalling allowed")
                if channel == 4:
                    check(len(p) > 9, "Empty attribute frame")
                    check(
                        p[9]
                        in (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 30),
                        "Only ATT discovery, reads, confirmation or a gated request",
                    )
                    if p[9] == 0x12:
                        check(self.protected and self.relay, "Read-only probe forbids writes")
                        check(integer(p[5:7]) == len(p) - 9, "Split writes forbidden")
                        self.bound.write(p[9:])
                        self.applicationWrites += 1
                self.continuation = integer(p[5:7]) - (len(p) - 9)
                check(0 <= self.continuation <= 1024, "Invalid data length")
            return
        check(p[0] == 1 and len(p) == 4 + p[3], "Invalid command structure")
        op = integer(p[1:3])
        d = p[4:]
        if op == 0x0C03 or op in self.INIT or op == 0x2005 or op == 0x0C84:
            return super().request(p)
        check(self.reset and self.controller and self.addressed, "Fresh random address required")
        if op in (0x2041, 0x200B):
            if op == 0x2041:
                check(
                    len(d) == 8 and d[:4] == b"\1\0\1\0",
                    "Passive extended scan with own static identity only",
                )
            else:
                check(
                    len(d) == 7 and d[0] == 0 and d[5:] == b"\1\0",
                    "Passive scan with own static identity only",
                )
            check(not self.used and not self.scanning, "Scan already started")
            self.scan_configured = True
            return
        if op in (0x200C, 0x2042):
            check(len(d) in (2, 6) and d[0] <= 1, "Invalid scanning parameters")
            if d[0]:
                check(self.scan_configured and not self.used, "Passive scan not configured")
                self.scanning = True
            else:
                self.scanning = False
            return
        if op in (0x200D, 0x2043):
            check(not self.used and not self.scanning, "Single outgoing link")
            if op == 0x2043:
                check(
                    len(d) == 26 and d[0] == 0 and d[1] == 1 and d[9] == 1,
                    "Central must use random static address",
                )
                peer = (d[2], d[3:9])
            else:
                check(
                    len(d) == 25 and d[4] == 0 and d[12] == 1,
                    "Central must use random static address",
                )
                peer = (d[5], d[6:12])
            now = time.monotonic()
            fresh = [a for a, at in self.matches.items() if now - at < 7]
            check(
                len(fresh) == 1
                and fresh[0] == peer
                and peer[1] != self.own
                and peer[1] != self.controller,
                "Only a unique recent service match",
            )
            self.destination = peer
            self.used = True
            return
        if op == 0x200E:
            check(
                self.used and self.handle is None and not self.closed and len(d) == 0,
                "Unexpected cancel",
            )
            return
        if op == 0x2019:
            check(
                not self.encryption_requested
                and self.handle is not None
                and integer(d[:2]) == self.handle
                and len(d) == 28,
                "Only resume an existing matching link",
            )
            self.encryption_requested = True
            return
        if op in self.LINK and op not in (0x201A, 0x201B):
            return super().request(p)
        raise GuardError(f"Command {op:04x} not permitted")

    def response(self, p):
        if p[0] == 2:
            super().response(p)
            if self.protected and self.relay:
                self.bound.monitor(p)
            return
        check(p[0] == 4 and len(p) >= 3 and len(p) == p[2] + 3, "Malformed event")
        if p[1] == 0x3E and p[3] in (2, 13) and self.scanning:
            ext = p[3] == 13
            i = 5
            for _ in range(p[4]):
                h = 24 if ext else 9
                check(len(p) >= i + h, "Short advertisement")
                t = i + 2 if ext else i + 1
                body = i + h
                end = body + p[body - 1]
                check(end <= len(p), "Short advertising payload")
                if SERVICE in p[body:end] and ((ext and p[i] & 1) or (not ext and p[i] in (0, 1))):
                    self.matches[(p[t], p[t + 1 : t + 7])] = time.monotonic()
                i = end + int(not ext)
        if p[1] == 0x3E and p[3] in (1, 10, 41) and p[4] == 0:
            check(
                self.used
                and self.handle is None
                and not self.closed
                and p[7] == 0
                and (p[8], p[9:15]) == self.destination,
                "Unexpected connection",
            )
            self.handle = integer(p[5:7])
            return
        if p[1] in (0x08, 0x59):
            check(
                self.handle is not None
                and integer(p[4:6]) == self.handle
                and self.encryption_requested,
                "Unexpected encryption event",
            )
            check(
                p[3] == 0 and p[6] == 1 and (p[1] != 0x59 or p[7] == 16),
                "Encryption did not resume",
            )
            self.protected = True
            self.encryption_ok = True
        if p[1] == 0x05:
            self.protected = False
        return super().response(p)
