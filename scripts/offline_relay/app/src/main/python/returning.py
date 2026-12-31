"""Android guest. Reuse one previously authenticated LE bond, never enroll or alter it."""

import asyncio, json, logging, os, re, contextlib, hashlib, time
from pathlib import Path
from labphone import identity, authenticated, require, Rejected, peer_ok, open_pipe

logging.disable(logging.CRITICAL)
SERVICE = "e7e01000-4a76-4b53-9c8f-c7a12b00d340"
INFO = SERVICE.replace("1000-", "1001-")
RX = SERVICE.replace("1000-", "1002-")
TX = SERVICE.replace("1000-", "1003-")
wire = bytes.fromhex(SERVICE.replace("-", ""))[::-1]


class Returning:
    def __init__(self, ui, root, target):
        self.ui = ui
        self.root = Path(root)
        self.target = target
        self.name = "Virtual Android phone"
        self.phase = "initialization"
        self.good = False
        self.pair_attempt = False
        self.status_log = []

    def status(self, label):
        self.phase = label
        self.status_log.append(label)
        self.ui.status(self.name, label)

    def no_pairing(self, *args):
        self.pair_attempt = True
        raise Rejected()

    async def init(self):
        from bumble import hci, keys, crypto
        from bumble.crypto.cryptography import EccKey

        require(crypto.EccKey is EccKey)
        self.mac, self.irk, self.name = identity(str(self.root), hci)
        self.status("Loading existing record")

        class ReadOnly(keys.JsonKeyStore):
            async def delete(self, *args):
                raise Rejected()

            async def update(self, *args):
                raise Rejected()

            async def delete_all(self):
                raise Rejected()

        self.store = ReadOnly(namespace="lab", filename=str(self.root / "bond"))
        entries = await self.store.get_all()
        require(len(entries) == 1 and authenticated(entries[0][1]))
        self.peer = hci.Address(entries[0][0])
        require(
            peer_ok(self.peer, self.target) and self.mac.address_bytes != self.peer.address_bytes
        )
        self.original = self.snapshot()
        self.status("Bond verified from storage")

    def snapshot(self):
        return tuple(
            hashlib.sha256((self.root / name).read_bytes()).digest()
            for name in ("identity", "bond")
        )

    async def resolve(self, dev):
        from bumble import hci

        found = asyncio.get_running_loop().create_future()

        def advert(report):
            if (
                found.done()
                or not report.is_connectable
                or report.is_scan_response
                or wire not in report.data_bytes
            ):
                return
            addr = report.address
            if addr == self.peer or (
                addr.is_resolvable and dev.address_resolver.resolve(addr) == self.peer
            ):
                found.set_result(addr)

        dev.on(dev.EVENT_ADVERTISEMENT, advert)
        try:
            await dev.start_scanning(
                active=False,
                own_address_type=hci.OwnAddressType.RANDOM,
                scanning_phys=(hci.Phy.LE_1M,),
            )
            return await asyncio.wait_for(found, 16)
        finally:
            dev.remove_listener(dev.EVENT_ADVERTISEMENT, advert)
            if dev.scanning:
                await asyncio.wait_for(dev.stop_scanning(), 3)

    def valid(self):
        return (
            self.good
            and not self.pair_attempt
            and self.conn.is_encrypted
            and self.conn.handle in self.dev.connections
        )

    async def connect(self, channel):
        from bumble import device, hci, core
        from bumble.transport.common import StreamPacketSink, StreamPacketSource

        self.status("Ready for local radio")
        sock = await open_pipe(channel, self.mac, self.name)
        self.status("Starting central")
        loop = asyncio.get_running_loop()

        class Source(StreamPacketSource):
            def connection_lost(s, exc):
                self.good = False
                s.on_transport_lost()

        self.transport, source = await loop.connect_accepted_socket(Source, sock)
        config = device.DeviceConfiguration(
            name=self.name,
            address=self.mac,
            irk=self.irk,
            le_enabled=True,
            classic_enabled=False,
            classic_accept_any=False,
            classic_smp_enabled=False,
            le_privacy_enabled=False,
            address_resolution_offload=False,
            address_generation_offload=False,
            connectable=False,
            discoverable=False,
            smp_debug_mode=False,
            identity_address_type=1,
        )
        self.dev = dev = device.Device.from_config_with_hci(
            config, source, StreamPacketSink(self.transport)
        )
        dev.keystore = self.store
        dev.pairing_config_factory = self.no_pairing
        await asyncio.wait_for(dev.power_on(), 10)
        require(
            self.mac == dev.static_address == dev.random_address
            and dev.public_address.address_bytes != self.mac.address_bytes
        )
        require(not dev.classic_enabled and not dev.le_privacy_enabled and self.mac.is_static)
        self.status("Scanning for saved player")
        address = await self.resolve(dev)
        self.status("Connecting to matched player")
        self.conn = conn = await asyncio.wait_for(
            dev.connect_le(address, own_address_type=hci.OwnAddressType.RANDOM, timeout=9), 13
        )
        require(
            conn.role == hci.Role.CENTRAL
            and conn.self_address == self.mac
            and conn.peer_address == self.peer
        )
        require(conn.self_address.is_static and not conn.self_address.is_public)

        def dropped(*args):
            self.good = False

        conn.on(conn.EVENT_DISCONNECTION, dropped)
        conn.on(conn.EVENT_PAIRING_START, self.no_pairing)
        self.status("Restoring encryption")
        await asyncio.wait_for(conn.encrypt(), 6)
        require(conn.is_encrypted and not self.pair_attempt and self.snapshot() == self.original)
        self.good = True
        self.status("Existing bond encrypted")
        self.gatt = peer = device.Peer(conn)
        await asyncio.sleep(0.55)
        self.status("MTU negotiation")
        self.mtu = await asyncio.wait_for(peer.request_mtu(247), 6)
        self.status("Service discovery")
        services = await asyncio.wait_for(peer.discover_services([core.UUID(SERVICE)]), 6)
        require(len(services) == 1 and self.valid())
        chars = await asyncio.wait_for(peer.discover_characteristics(service=services[0]), 6)
        self.info, self.rx, self.tx = [
            next(c for c in chars if c.uuid == core.UUID(uid)) for uid in (INFO, RX, TX)
        ]
        self.status("Reading protected service")
        self.metadata = await asyncio.wait_for(peer.read_value(self.info), 6)
        meta = json.loads(self.metadata)
        require(
            self.valid()
            and meta.get("v") == 1
            and meta.get("appAuth") == "DAS1"
            and meta.get("appCert") == "DIC1"
        )
        require(meta.get("security") == "bond-mitm-certificate-and-local-approval")
        self.status("Protected read passed")

    async def close(self):
        self.good = False
        if hasattr(self, "dev"):
            if getattr(self, "conn", None) and self.conn.handle in self.dev.connections:
                with contextlib.suppress(Exception):
                    await asyncio.wait_for(self.conn.disconnect(), 4)
            with contextlib.suppress(Exception):
                await asyncio.wait_for(self.dev.power_off(), 2)
        if hasattr(self, "transport"):
            self.transport.close()
        if hasattr(self, "original"):
            require(self.original == self.snapshot())


async def main(session, channel, mode):
    asyncio.get_running_loop().set_exception_handler(lambda *args: None)
    await session.init()
    if mode == "verify":
        return
    require(mode == "probe")
    try:
        await session.connect(channel)
        await asyncio.sleep(0.6)
        require(session.valid())
    finally:
        await session.close()
    require(not session.pair_attempt)
    session.status("Encrypted reconnect verified")


def start(ui, root, channel, target, mode):
    os.umask(0o077)
    app = Returning(ui, root, target)
    try:
        asyncio.run(main(app, channel, mode))
    except BaseException as err:
        category = type(err).__name__
        if category == "ATT_Error":
            category += " code " + str(int(err.error_code))
        if app.pair_attempt:
            category = "New pairing refused"
        if isinstance(err, ImportError) and err.name and re.fullmatch(r"[A-Za-z_.]+", err.name):
            category += " " + err.name
        if isinstance(err, OSError) and err.errno:
            category += " " + str(err.errno)
        ui.status(app.name, "Stopped at " + app.phase + " (" + category + ")")
