"""No radios or ADB. Synthetic wire frames and controller events only."""

import base64, copy, json, os, struct, sys, unittest, uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from bounded_att import wire, Limit, GuardError, RX, TX
from return_policy import CentralGuard


def packet(v):
    return json.dumps(v, separators=(",", ":")).encode()


def b64(v):
    return base64.b64encode(v).decode("ascii")


def example():
    # Synthetic format only. No real app keys or signing operation.
    return dict(
        v=1,
        id=str(uuid.uuid4()),
        type="HELLO",
        args=dict(
            appAuth="DAS1",
            appCert="DIC1",
            directApproval="DPA1",
            appKey=b64(base64.b64decode("MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE") + os.urandom(64)),
        ),
    )


def challenge(rid):
    return dict(
        v=1,
        id=rid,
        type="HELLO",
        hostEpoch="V" * 22,
        data=dict(
            maxMessage=65536,
            needsCertificate=True,
            pairingSecurity="Authenticated bond, verified installation and local approval",
            appAuth="DAS1",
            appCert="DIC1",
            challenge=b64(os.urandom(32)),
            supportsDirectCheck=True,
        ),
    )


def acl(data, cid=4, start=2):
    chunk = struct.pack("<HH", len(data), cid) + data
    return b"\x02" + struct.pack("<HH", start << 12 | 1, len(chunk)) + chunk


def gate(relay=True):
    g = CentralGuard("C0:11:22:33:44:55", "DAP Lab TESTS", relay=relay)
    g.handle = 1
    g.protected = True
    return g


def discover(g):
    g.response(acl(b"\x09\x15\x11\x00\x08\x12\x00" + RX + b"\x13\x00\x20\x14\x00" + TX))
    g.response(acl(b"\x05\x01\x15\x00\x02\x29"))


ccc = b"\x12\x15\x00\x02\x00"
rx = b"\x12\x12\x00"


class Envelope(unittest.TestCase):
    def test_roundtrip(self):
        for cap in [20, 21, 27, 153, 182, 241, 244, 253, 512]:
            d = example()
            hello = packet(d).replace(b"/", b"\\/")
            self.assertEqual(wire.request(hello), d["id"])
            proof = packet(challenge(d["id"]))
            wire.reply(proof, d["id"])
            for body in (hello, proof):
                s = wire.Single(1024)
                for part in wire.split(body, cap, 545):
                    self.assertLessEqual(len(part), cap)
                    out = s.put(part)
                self.assertEqual(body, out)
                with self.assertRaises(wire.Refused):
                    s.put(part)

    def test_operations_refused(self):
        for op in (
            "AUTHORIZE",
            "REQUEST_CONTROL",
            "PLAY",
            "PAUSE",
            "GET_STATE",
            "HELLO ",
            "hello",
            "HELLO\0",
            "BROWSE",
            "APPROVAL_TEST",
        ):
            d = example()
            d["type"] = op
            with self.assertRaises(wire.Refused):
                wire.request(packet(d))

    def test_ambiguous_envelope_refused(self):
        req = packet(example())
        for body in (
            req + b"\n",
            req + b"\0",
            req + req,
            b"DAS1" + req,
            req.replace(b'"v":1', b'"v":true'),
            req.replace(b'"v":1', b'"v":1,"v":1'),
            req.replace(b'"v":1', b'"v":1e0'),
            req.replace(b'"type":"HELLO"', b'"type":"AUTHORIZE","type":"HELLO"'),
            req.replace(b'"args":{', b'"args":{"certificateProof":"ignored",'),
            b'{"v":NaN}',
            b"\xff",
            b" " * 513,
        ):
            with self.assertRaises(wire.Refused):
                wire.request(body)

    def test_wrong_args(self):
        for k, v in [
            ("appKey", ""),
            ("appAuth", "new"),
            ("appCert", False),
            ("directApproval", ""),
            ("directChain", []),
            ("proof", ""),
            ("source", ""),
        ]:
            d = example()
            d["args"][k] = v
            with self.assertRaises(wire.Refused):
                wire.request(packet(d))

    def test_reply_match(self):
        rid = example()["id"]
        good = challenge(rid)
        for patch in (
            dict(needsCertificate=False),
            dict(directApproval="DPA1"),
            dict(challenge="test"),
            dict(appCert=""),
            dict(approved=True),
        ):
            d = copy.deepcopy(good)
            d["data"].update(patch)
            with self.assertRaises(wire.Refused):
                wire.reply(packet(d), rid)
        with self.assertRaises(wire.Refused):
            wire.reply(packet(good), example()["id"])
        with self.assertRaises(wire.Refused):
            wire.reply(packet(good), rid, True)

    def test_frames(self):
        chunks = wire.split(packet(example()), 20, 4)
        for pieces in [
            [chunks[1]],
            [chunks[0], chunks[0]],
            [chunks[0], chunks[2]],
            [chunks[0], wire.split(b"x" * 140, 20, 9)[1]],
            [b""],
            [b"D\x01" + b"\0" * 9],
            [b"D\x01\0\1\0\0\0\1" + b"a" * 505],
            [b"X" + chunks[0][1:]],
        ]:
            s = wire.Single(512)
            with self.assertRaises(wire.Refused):
                for p in pieces:
                    s.put(p)
            with self.assertRaises(wire.Refused):
                s.put(chunks[0])
        s = wire.Single(32)
        with self.assertRaises(wire.Refused):
            for p in chunks:
                s.put(p)


class Radio(unittest.TestCase):
    def test_read_only(self):
        g = gate(False)
        g.request(acl(b"\x0a\x03\x00"))
        with self.assertRaises(GuardError):
            g.request(acl(ccc))
        self.assertEqual(g.applicationWrites, 0)

    def test_service_and_ccc(self):
        g = gate()
        with self.assertRaises(GuardError):
            g.request(acl(ccc))
        for body in [ccc[:-2] + b"\x01\x00", ccc[:-1], rx + b"aa", b"\x12\x16\x00\2\0"]:
            g = gate()
            discover(g)
            with self.assertRaises(GuardError):
                g.request(acl(body))

    def test_single_hello(self):
        for size in (20, 100, 244):
            g = gate()
            discover(g)
            g.request(acl(ccc))
            frames = wire.split(packet(example()), size, 3)
            for p in frames:
                g.request(acl(rx + p))
            self.assertTrue(g.bound.finished)
            self.assertEqual(g.applicationWrites, 1 + len(frames))
            for p in [rx + frames[0], ccc, rx + wire.split(b"DAS1" + os.urandom(100), 20, 5)[0]]:
                with self.assertRaises(GuardError):
                    g.request(acl(p))

    def test_wrong_request_cannot_complete(self):
        for body in [packet(dict(example(), type="AUTHORIZE")), b"DAS1" + os.urandom(180), b"bad"]:
            g = gate()
            discover(g)
            g.request(acl(ccc))
            with self.assertRaises(GuardError):
                for frame in wire.split(body, 20, 2):
                    g.request(acl(rx + frame))
            self.assertFalse(g.bound.finished)
            with self.assertRaises(GuardError):
                g.request(acl(rx + wire.split(packet(example()), 20, 3)[0]))

    def test_fragmented_discovery(self):
        g = gate()
        data = acl(b"\x09\x15\x11\x00\x08\x12\x00" + RX + b"\x13\x00\x20\x14\x00" + TX)
        first, rest = data[5:32], data[32:]
        g.response(b"\x02" + struct.pack("<HH", 0x2001, len(first)) + first)
        self.assertFalse(g.bound.attributes)
        g.response(b"\x02" + struct.pack("<HH", 0x1001, len(rest)) + rest)
        g.response(acl(b"\x05\x01\x15\x00\x02\x29"))
        g.request(acl(ccc))
        self.assertTrue(g.bound.ccc)

    def test_outgoing_partial_write(self):
        g = gate()
        discover(g)
        g.request(acl(ccc))
        parts = wire.split(packet(example()), 20, 2)
        g.request(acl(rx + parts[0]))
        partial = acl(rx + parts[1])[5:-2]
        with self.assertRaises(GuardError):
            g.request(b"\x02" + struct.pack("<HH", 0x2001, len(partial)) + partial)
        self.assertFalse(g.bound.finished)

    def test_only_matching_encryption_counts(self):
        for state in ((1, 1, 1), (0, 1, 0), (0, 2, 1)):
            g = gate()
            g.protected = False
            g.encryption_requested = True
            with self.assertRaises(GuardError):
                g.response(b"\x04\x08\x04" + struct.pack("<BHB", *state))
            self.assertFalse(g.encryption_ok)
            self.assertFalse(g.protected)
        g = gate()
        g.encryption_requested = True
        g.response(b"\x04\x08\x04\x00\x01\x00\x01")
        self.assertTrue(g.encryption_ok)
        g.response(b"\x04\x05\x04\x00\x01\x00\x13")
        self.assertTrue(g.closed)
        self.assertFalse(g.protected)
        with self.assertRaises(GuardError):
            g.request(acl(ccc))

    def test_wrong_peer_and_ambiguous_advertisements(self):
        import time

        for candidates in ((), (b"A" * 6, b"B" * 6), (b"C" * 6,)):
            g = gate()
            g.reset = True
            g.controller = b"P" * 6
            g.addressed = True
            g.matches = {(1, p): time.monotonic() for p in candidates}
            body = b"\x00\x01\x01" + b"A" * 6 + b"\x01" + bytes(16)
            with self.assertRaises(GuardError):
                g.request(b"\x01\x43\x20\x1a" + body)
            self.assertFalse(g.used)

    def test_no_pair_no_alternate_writes(self):
        for p in [
            acl(b"\1" * 7, cid=6),
            acl(b"\1" * 7, cid=1),
            acl(b"\1" * 7, start=1),
            *[acl(bytes([op]) + b"\1" * 6) for op in (0x16, 0x18, 0x52, 0xD2, 0x30, 0xFF)],
        ]:
            with self.assertRaises(GuardError):
                gate().request(p)
        g = gate()
        discover(g)
        g.protected = False
        with self.assertRaises(GuardError):
            g.request(acl(ccc))

    def test_no_repair_or_wrong_identity(self):
        g = gate()
        g.reset = True
        g.controller = b"P" * 6
        g.addressed = True
        for op in (0x201A, 0x201B, 0x200A, 0x2006, 0x2008, 0x2036, 0x2039, 0x0405):
            with self.assertRaises(GuardError):
                g.request(b"\x01" + struct.pack("<HB", op, 2) + b"\1\0")
        with self.assertRaises(GuardError):
            g.request(b"\x01\x05\x20\x06" + b"P" * 6)
        with self.assertRaises(GuardError):
            g.response(b"\x04\x08\x04\x00\x01\x00\x01")


if __name__ == "__main__":
    unittest.main(verbosity=2)
