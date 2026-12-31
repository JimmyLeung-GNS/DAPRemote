"""Transport is ADB localabstract only. The guest owns its LE identity and bond."""

import os, asyncio, logging, re, secrets, socket, struct, json, hashlib, string
from pathlib import Path

logging.disable(logging.CRITICAL)
phase = "startup"


class Rejected(Exception):
    pass


def require(ok):
    if not ok:
        raise Rejected()


def identity(path, hci):
    root = Path(path)
    config = root / "identity"
    require(config.exists() and (root / "bond").exists())
    doc = json.loads(config.read_text())
    mac = hci.Address(doc["address"], hci.Address.RANDOM_DEVICE_ADDRESS)
    irk = bytes.fromhex(doc["irk"])
    require(mac.is_static and not mac.is_public and len(irk) == 16 and any(irk))
    require(re.fullmatch("DAP Lab [A-Z]{5}", doc["name"]))
    return mac, irk, doc["name"]


def peer_ok(addr, target):
    return (
        addr.is_public
        and hashlib.sha256(addr.to_string(False).encode("ascii")).hexdigest() == target
    )


def authenticated(entry):
    return (
        entry.ltk is not None
        and entry.ltk.authenticated
        and len(entry.ltk.value) == 16
        and entry.link_key is None
        and entry.irk is not None
    )


async def open_pipe(channel, mac, name):
    global phase
    phase = "local transport"
    loop = asyncio.get_running_loop()
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
        listener.setblocking(False)
        listener.bind("\0dapbond." + channel)
        listener.listen(1)
        sock, _ = await asyncio.wait_for(loop.sock_accept(listener), 145)
    try:
        pid, uid, gid = struct.unpack(
            "3i", sock.getsockopt(socket.SOL_SOCKET, getattr(socket, "SO_PEERCRED", 17), 12)
        )
        require(uid == 2000)
        await loop.sock_sendall(
            sock, ("LAB1 " + mac.to_string(False) + " " + name + "\n").encode("ascii")
        )
        require(await asyncio.wait_for(loop.sock_recv(sock, 1), 8) == b"1")
        return sock
    except BaseException:
        sock.close()
        raise
