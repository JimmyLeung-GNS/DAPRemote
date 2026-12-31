"""Only the opening, unauthenticated exchange. Never generate requests or log payloads."""

import base64, json, re, struct


class Refused(Exception):
    pass


def need(v):
    if not v:
        raise Refused()


def unique(pairs):
    obj = dict(pairs)
    need(len(obj) == len(pairs))
    return obj


def envelope(raw, limit):
    need(type(raw) is bytes and 1 <= len(raw) <= limit)
    try:
        v = json.loads(raw.decode("ascii"), object_pairs_hook=unique)
        need(isinstance(v, dict) and type(v["v"]) is int and v["v"] == 1 and v["type"] == "HELLO")
        need(
            isinstance(v["id"], str)
            and re.fullmatch(
                "[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}", v["id"]
            )
        )
        # The stock Android JSONObject encoder escapes slash. No alternate or
        # invalid JSON, mixed escapes, trailing bytes, extra fields or duplicate keys.
        form = json.dumps(v, allow_nan=False, separators=(",", ":")).encode("ascii")
        need(raw in (form, form.replace(b"/", b"\\/")))
        return v
    except Exception:
        raise Refused() from None


def decoded(value, size):
    try:
        need(isinstance(value, str) and 1 <= len(value) <= 192)
        raw = base64.b64decode(value, validate=True)
        need(len(raw) == size and base64.b64encode(raw).decode("ascii") == value)
        return raw
    except Exception:
        raise Refused() from None


def request(payload):
    v = envelope(payload, 512)
    need(set(v) == {"v", "id", "type", "args"} and type(v["args"]) is dict)
    a = v["args"]
    fields = {"appAuth", "appCert", "appKey"}
    if "directApproval" in a:
        need(a["directApproval"] == "DPA1")
        fields.add("directApproval")
    need(set(a) == fields and a["appAuth"] == "DAS1" and a["appCert"] == "DIC1")
    key = decoded(a["appKey"], 91)
    need(key.startswith(base64.b64decode("MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE")))
    return v["id"]


def reply(payload, rid, direct=False):
    v = envelope(payload, 1024)
    need(
        set(v) == {"v", "id", "type", "data", "hostEpoch"}
        and v["id"] == rid
        and type(v["data"]) is dict
    )
    need(type(v["hostEpoch"]) is str and re.fullmatch("[A-Za-z0-9_-]{22}", v["hostEpoch"]))
    d = v["data"]
    fields = {
        "maxMessage",
        "pairingSecurity",
        "appCert",
        "needsCertificate",
        "supportsDirectCheck",
        "appAuth",
        "challenge",
    }
    if direct:
        need(d.get("directApproval") == "DPA1")
        fields.add("directApproval")
    need(
        set(d) == fields
        and d["needsCertificate"] is (not direct)
        and d["supportsDirectCheck"] is True
    )
    need(d["maxMessage"] == 65536 and d["appAuth"] == "DAS1" and d["appCert"] == "DIC1")
    need(d["pairingSecurity"] == "Authenticated bond, verified installation and local approval")
    decoded(d["challenge"], 32)


class Single:
    """Single contiguous bounded frame series. Consume even when validation fails."""

    def __init__(self, max_bytes):
        self.limit = max_bytes
        self.key = None
        self.data = bytearray()
        self.index = 0
        self.final = False

    def put(self, part):
        try:
            need(not self.final and type(part) is bytes and 9 <= len(part) <= 512)
            flag, ver, stream, n, count = struct.unpack(">BBHHH", part[:8])
            need((flag, ver) == (0x44, 1) and n == self.index and n < count <= 96)
            if self.key is None:
                self.key = stream, count
            need((stream, count) == self.key and len(self.data) + len(part) - 8 <= self.limit)
            self.data.extend(part[8:])
            self.index += 1
            if self.index < count:
                return None
            self.final = True
            data = bytes(self.data)
            self.data.clear()
            return data
        except Exception:
            self.final = True
            self.data.clear()
            raise Refused() from None


def split(raw, capacity, stream):
    need(type(raw) is bytes and 0 < len(raw) <= 1024 and 20 <= capacity <= 512)
    width = capacity - 8
    n = (len(raw) + width - 1) // width
    need(n <= 96)
    return [
        struct.pack(">BBHHH", 0x44, 1, stream, i, n) + raw[i * width : (i + 1) * width]
        for i in range(n)
    ]
