"""Independent checks on outgoing ATT in the Windows and Linux radio paths.
Service discovery fixes the permissible handles. An ATT Write Request must fit
in one ACL packet. No execute, prepare, command, signed or subsequent writes.
"""

from pathlib import Path
import importlib.util
from bond_policy import check, integer, GuardError

spec = importlib.util.spec_from_file_location(
    "bounded_wire", Path(__file__).resolve().parents[1] / "app/src/main/python/onehello.py"
)
wire = importlib.util.module_from_spec(spec)
spec.loader.exec_module(wire)
RX = bytes.fromhex("e7e010024a764b539c8fc7a12b00d340")[::-1]
TX = bytes.fromhex("e7e010034a764b539c8fc7a12b00d340")[::-1]


class Limit:
    def __init__(self):
        self.attributes = {}
        self.descriptors = set()
        self.stream = wire.Single(512)
        self.finished = False
        self.ccc = False
        self.count = 0
        self.partial = bytearray()
        self.want = 0

    def monitor(self, p):
        boundary = integer(p[1:3]) >> 12 & 3
        if boundary in (0, 2):
            self.partial.clear()
            self.want = 0
            if len(p) >= 10 and p[7:9] == b"\x04\x00" and p[9] in (0x09, 0x05):
                self.want = integer(p[5:7])
                self.partial.extend(p[9:])
        elif boundary == 1 and self.want:
            self.partial.extend(p[5:])
        if not self.want or len(self.partial) < self.want:
            return
        data = bytes(self.partial)
        check(len(data) == self.want <= 517 and self.want >= 2, "Short discovery reply")
        self.want = 0
        self.partial.clear()
        if data[:2] == b"\x09\x15":
            check((len(data) - 2) % 21 == 0, "Invalid characteristic list")
            for i in range(2, len(data), 21):
                u = data[i + 5 : i + 21]
                if u in (RX, TX):
                    check(
                        u not in self.attributes and (data[i + 2] & (8 if u == RX else 32)),
                        "Unexpected characteristic",
                    )
                    self.attributes[u] = integer(data[i + 3 : i + 5])
        elif data[:2] == b"\x05\x01":
            check((len(data) - 2) % 4 == 0, "Invalid descriptor list")
            for i in range(2, len(data), 4):
                if data[i + 2 : i + 4] == b"\x02\x29":
                    self.descriptors.add(integer(data[i : i + 2]))

    def write(self, packet):
        check(
            not self.finished and len(packet) >= 5 and packet[0] == 0x12,
            "Only first message may be sent",
        )
        handle = integer(packet[1:3])
        check(set(self.attributes) == {RX, TX}, "Undiscovered service")
        if not self.ccc:
            check(
                len(packet) == 5
                and handle in self.descriptors
                and handle == self.attributes[TX] + 1
                and packet[3:] == b"\x02\x00",
                "Indications only",
            )
            self.ccc = True
            return
        check(handle == self.attributes[RX], "Wrong write destination")
        try:
            data = self.stream.put(packet[3:])
            if data is not None:
                wire.request(data)
                self.finished = True
        except wire.Refused:
            raise GuardError("Invalid opening request") from None
        self.count += 1
