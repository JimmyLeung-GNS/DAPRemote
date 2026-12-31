"""Opt-in LE peripheral only. No Classic, initiating, scanning or controller key management."""

import hashlib, re


def integer(x):
    return int.from_bytes(x, "little")


class GuardError(Exception):
    pass


def check(ok, why):
    if not ok:
        raise GuardError(why)


def fingerprint(hci):
    return hashlib.sha256(":".join(f"{b:02X}" for b in reversed(hci)).encode("ascii")).hexdigest()


class Gate:
    # Controller initialization and local reads needed by the LE-only stack.
    INIT = frozenset(
        [
            0x1001,
            0x1002,
            0x1003,
            0x1004,
            0x1005,
            0x1009,
            0x2002,
            0x2003,
            0x201C,
            0x2023,
            0x202A,
            0x202F,
            0x203A,
            0x203B,
            0x2060,
            0x0C01,
            0x0C63,
            0x2001,
            0x2024,
            0x0C6D,
        ]
    )
    # Only for the one incoming link. All data passes unchanged.
    LINK = frozenset(
        [
            0x0406,
            0x041D,
            0x1408,
            0x2013,
            0x2016,
            0x201A,
            0x201B,
            0x2020,
            0x2021,
            0x2022,
            0x2030,
            0x2032,
        ]
    )

    def __init__(self, address, name, expected_controller=None):
        check(re.fullmatch(r"(?:[A-F0-9]{2}:){5}[A-F0-9]{2}", address), "Invalid address")
        self.own = bytes.fromhex(address.replace(":", ""))[::-1]
        check(
            (self.own[5] >> 6) == 3
            and (integer(self.own) & ((1 << 46) - 1)) not in (0, (1 << 46) - 1),
            "Invalid static random",
        )
        check(re.fullmatch("DAP Lab [A-Z]{5}", name), "Unexpected ad name")
        self.ad = b"\x02\x01\x06" + bytes([len(name) + 1, 9]) + name.encode("ascii")
        self.expected = expected_controller
        self.controller = None
        self.reset = self.addressed = self.params = self.own_set = self.data = self.enabled = (
            self.used
        ) = self.closed = False
        self.handle = None
        self.extended = None
        self.adv_handle = None
        self.reads = 0

    def request(self, p):
        check(len(p) >= 4, "Short packet")
        if p[0] == 2:
            check(
                self.handle is not None
                and self.handle == (integer(p[1:3]) & 0xFFF)
                and integer(p[3:5]) == len(p) - 5,
                "Unrelated ACL",
            )
            return
        check(p[0] == 1 and len(p) == 4 + p[3], "Malformed command")
        op = integer(p[1:3])
        d = p[4:]
        if op == 0x0C03:
            check(not self.reset and not d, "Unexpected controller reset")
            self.reset = True
            return
        check(self.reset, "No reset")
        if op in self.INIT:
            if op == 0x0C6D:
                check(d in (b"\x01\x00", b"\x01"), "LE support only")
            if op == 0x1009:
                self.reads += 1
            return
        if op in self.LINK:
            check(
                self.handle is not None and self.handle == integer(d[:2]),
                "Command for unrelated link",
            )
            return
        if op == 0x0C84:  # no lowering the minimum
            check(d == bytes([16]), "Encryption policy")
            return
        if op == 0x2005:
            check(
                self.controller is not None
                and self.controller != self.own
                and d == self.own
                and not self.used,
                "Unexpected LE identity",
            )
            self.addressed = True
            return
        if op in (0x2036, 0x2006):
            self.extended = op == 0x2036
            check(self.addressed and not self.used, "No distinct static address")
            if self.extended:
                check(
                    len(d) == 25
                    and integer(d[1:3]) == 0x13
                    and d[9] == 7
                    and d[10] == 1
                    and d[18] == 0,
                    "Extended advertising must be random undirected LE",
                )
                self.adv_handle = d[0]
            else:
                check(
                    len(d) == 15 and d[4] == 0 and d[5] == 1 and d[13:] == b"\x07\x00",
                    "Legacy advertising must be random undirected LE",
                )
            self.params = True
            return
        if op == 0x2035:
            check(
                self.params
                and self.extended
                and not self.used
                and len(d) == 7
                and d[0] == self.adv_handle
                and d[1:] == self.own,
                "Wrong LE set address",
            )
            self.own_set = True
            return
        if op in (0x2037, 0x2038, 0x2008, 0x2009):
            check(self.addressed and not self.used, "No local identity")
            if op in (0x2037, 0x2038):
                check(
                    self.extended
                    and len(d) >= 4
                    and d[0] == self.adv_handle
                    and d[1] == 3
                    and len(d) == 4 + d[3],
                    "Invalid advertising data",
                )
                body = d[4:]
            else:
                check(len(d) == 32 and d[0] <= 31, "Legacy data")
                body = d[1 : 1 + d[0]]
            if op in (0x2037, 0x2008):
                check(body == self.ad, "Unexpected advertisement")
                self.data = True
            else:
                check(not body, "Scan response blocked")
            return
        if op in (0x200A, 0x2039):
            if d in (b"\0", b"\0\0") or (
                op == 0x2039 and d[:2] == b"\0\1" and len(d) == 6 and d[2] == self.adv_handle
            ):
                self.enabled = False
                return
            check(
                not self.used and self.data and self.params and self.addressed,
                "Incomplete advertising setup",
            )
            if op == 0x2039:
                check(
                    self.extended
                    and self.own_set
                    and len(d) == 6
                    and d[:2] == b"\1\1"
                    and d[2] == self.adv_handle,
                    "Expected one static LE advertising set",
                )
            else:
                check(not self.extended and d == b"\1", "Legacy advertising not configured")
            self.enabled = self.used = True
            return
        if op == 0x203C:
            check(
                self.extended and d == bytes([self.adv_handle]) and not self.enabled,
                "Only remove completed lab advertisement",
            )
            return
        raise GuardError(f"Command {op:04x} not permitted")

    def response(self, p):
        if p[0] == 2:
            check(
                self.handle is not None
                and (integer(p[1:3]) & 0xFFF) == self.handle
                and integer(p[3:5]) == len(p) - 5,
                "Unexpected controller ACL",
            )
            return
        check(p[0] == 4 and len(p) >= 3 and len(p) == p[2] + 3, "Malformed event")
        if p[1] == 0x0E and p[4:6] == b"\x09\x10":
            check(
                self.reads > 0 and len(p) == 13 and not p[6] and p[7:] != self.own,
                "Radio address not verified",
            )
            check(
                not self.expected or fingerprint(p[7:]) == self.expected, "Incorrect physical radio"
            )
            self.controller = p[7:]
        if p[1] == 0x3E and p[3] in (0x01, 0x0A, 0x29) and p[4] == 0:
            check(
                self.enabled and self.handle is None and not self.closed and p[7] == 1,
                "Wrong role or connection",
            )
            self.enabled = False
            self.handle = integer(p[5:7])
        if p[1] == 0x05 and not p[3]:
            check(
                self.handle is not None and self.handle == integer(p[4:6]), "Wrong disconnect event"
            )
            self.handle = None
            self.closed = True
