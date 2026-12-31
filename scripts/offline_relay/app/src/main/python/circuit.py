"""Emulator only. Two independent Bluetooth stacks and one validated opening exchange.
The upstream link closes before the regular Android app receives the challenge.
"""

import asyncio, contextlib, hashlib, json, os, re, secrets, socket, string, struct
from pathlib import Path
import onehello as wire
from returning import (
    Returning,
    Rejected,
    require,
    authenticated,
    peer_ok,
    open_pipe,
    SERVICE,
    INFO,
    RX,
    TX,
)


def token(chan, part):
    return hashlib.sha256((chan + "." + part).encode()).hexdigest()[:32]


class Report:
    def __init__(self):
        self.phase = "start"
        self.w = None

    async def listen(self, chan):
        loop = asyncio.get_running_loop()
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
            listener.setblocking(False)
            listener.bind("\0daprelay." + chan)
            listener.listen(1)
            s, _ = await asyncio.wait_for(loop.sock_accept(listener), 42)
        try:
            require(
                struct.unpack(
                    "3i", s.getsockopt(socket.SOL_SOCKET, getattr(socket, "SO_PEERCRED", 17), 12)
                )[1]
                == 2000
            )
            self.r, self.w = await asyncio.open_unix_connection(sock=s, limit=96)
            require(await self.receive(6) == token(chan, "supervisor"))
            self.send("Ready")
        except BaseException:
            s.close()
            raise

    def send(self, text):
        require(self.w and not self.w.is_closing() and re.fullmatch(r"[a-zA-Z0-9 ._-]{1,96}", text))
        self.w.write((text + "\n").encode("ascii"))

    async def receive(self, delay):
        raw = await asyncio.wait_for(self.r.readline(), delay)
        require(0 < len(raw) < 64 and raw[-1:] == b"\n")
        return raw[:-1].decode("ascii")

    def status(self, title, value):
        self.phase = value
        self.send(value)

    async def finish(self):
        if self.w:
            with contextlib.suppress(Exception):
                await self.w.drain()
                self.w.close()
                await self.w.wait_closed()


class Accessory:
    def __init__(self, up, guest, mode):
        self.up = up
        self.ui = up.ui
        self.guest = guest
        self.mode = mode
        self.local = mode == "local"
        self.direct = mode == "loop"
        self.path = up.root / "virtual-only"
        self.loop = asyncio.get_running_loop()
        self.link = None
        self.peer = None
        self.subscribed = False
        self.sealed = False
        self.exposed = False
        self.paired = self.loop.create_future()
        self.incoming = self.loop.create_future()
        self.blocked = self.loop.create_future()
        self.assembler = wire.Single(512)

    def status(self, text):
        self.ui.status("", text)

    def identity(self):
        from bumble import hci

        self.path.mkdir(mode=0o700, exist_ok=True)
        fn = self.path / "identity"
        if self.local and not fn.exists():
            require(not (self.path / "bond").exists())
            address = hci.Address.generate_static_address()
            doc = dict(
                address=address.to_string(False),
                irk=secrets.token_hex(16),
                name="DAP Relay "
                + "".join(secrets.choice(string.ascii_uppercase) for _ in range(5)),
            )
            with fn.open("x") as fp:
                json.dump(doc, fp)
                fp.flush()
                os.fsync(fp.fileno())
        d = json.loads(fn.read_text())
        self.address = hci.Address(d["address"], hci.Address.RANDOM_DEVICE_ADDRESS)
        self.irk = bytes.fromhex(d["irk"])
        self.name = d["name"]
        require(
            self.address.is_static
            and not self.address.is_public
            and len(self.irk) == 16
            and any(self.irk)
        )
        require(re.fullmatch(r"DAP Relay [A-Z]{5}", self.name))
        require(
            self.address.address_bytes
            not in (self.up.mac.address_bytes, self.up.peer.address_bytes)
        )

    def digest(self):
        return tuple(
            hashlib.sha256((self.path / f).read_bytes()).digest() for f in ("identity", "bond")
        )

    async def saved(self):
        from bumble import hci

        records = await self.store.get_all()
        require(len(records) == 1 and authenticated(records[0][1]))
        self.peer = hci.Address(records[0][0])
        require(
            peer_ok(self.peer, self.guest) and self.peer.address_bytes != self.address.address_bytes
        )
        return self.digest()

    async def setup(self, channel):
        from bumble import device, pairing, hci, keys
        from bumble.transport.common import StreamPacketSink, StreamPacketSource

        self.status("Checking local identity")
        self.identity()
        a = self

        class Match(pairing.PairingDelegate):
            seen = False
            accepted = False

            async def accept(self):
                return a.local and not self.seen and a.link is not None

            async def confirm(self, auto=False):
                return False

            async def display_number(self, *args):
                raise Rejected()

            async def get_number(self):
                return None

            async def compare_numbers(self, number, digits):
                if not a.local or self.seen or digits != 6 or not 0 <= number < 1000000:
                    return False
                self.seen = True
                a.ui.send("COMPARE " + f"{number:06d}")
                self.accepted = await a.ui.receive(23) == "MATCH"
                return self.accepted

        prompt = Match(io_capability=pairing.PairingDelegate.DISPLAY_OUTPUT_AND_YES_NO_INPUT)

        class LocalStore(keys.JsonKeyStore):
            async def delete(self, *args):
                raise Rejected()

            async def delete_all(self):
                raise Rejected()

            async def update(self, address, entry):
                require(a.local and prompt.accepted and a.link is not None and authenticated(entry))
                require(peer_ok(hci.Address(address), a.guest) and not await self.get_all())
                return await super().update(address, entry)

        self.store = LocalStore(namespace="emulator", filename=str(self.path / "bond"))
        if self.local:
            require(not await self.store.get_all())
        else:
            self.before = await self.saved()
        self.status("Virtual pipe ready")
        radio = await open_pipe(token(channel, "virtual"), self.address, self.name)

        class Source(StreamPacketSource):
            def connection_lost(s, exc):
                a.subscribed = False
                s.on_transport_lost()

        self.transport, source = await self.loop.connect_accepted_socket(Source, radio)
        config = device.DeviceConfiguration(
            name=self.name,
            address=self.address,
            irk=self.irk,
            le_enabled=True,
            classic_enabled=False,
            classic_smp_enabled=False,
            classic_accept_any=False,
            le_privacy_enabled=False,
            identity_address_type=1,
            address_resolution_offload=False,
            address_generation_offload=False,
            smp_debug_mode=False,
            advertising_interval_min=108,
            advertising_interval_max=128,
        )
        self.dev = dev = device.Device.from_config_with_hci(
            config, source, StreamPacketSink(self.transport)
        )
        dev.keystore = self.store

        def config_for(conn):
            require(
                self.local
                and self.link == conn
                and conn.self_address == self.address
                and not prompt.seen
            )
            return pairing.PairingConfig(
                sc=True,
                mitm=True,
                bonding=True,
                delegate=prompt,
                identity_address_type=pairing.PairingConfig.AddressType.RANDOM,
            )

        dev.pairing_config_factory = config_for
        self.gatt()

        def connected(conn):
            if (
                self.link is not None
                or conn.role != hci.Role.PERIPHERAL
                or conn.self_address != self.address
                or conn.self_address.is_public
            ):
                self.loop.create_task(conn.disconnect())
                return
            if not (
                peer_ok(conn.peer_address, self.guest)
                or (self.local and conn.peer_address.is_resolvable)
            ):
                self.status("Unexpected virtual peer")
                self.loop.create_task(conn.disconnect())
                return
            self.link = conn
            self.status("Virtual BLE connected")

            def dropped(*args):
                self.subscribed = False
                self.ui.send("Virtual BLE closed")

            def pairing(entry):
                if not self.paired.done():
                    ok = (
                        self.local
                        and prompt.accepted
                        and conn.sc
                        and conn.is_encrypted
                        and peer_ok(conn.peer_address, self.guest)
                        and authenticated(entry)
                    )
                    self.paired.set_result(bool(ok))

            def security(*args):
                if self.good(conn):
                    self.status("Virtual BLE encrypted")

            conn.on(conn.EVENT_PAIRING, pairing)
            conn.on(conn.EVENT_CONNECTION_ENCRYPTION_CHANGE, security)
            conn.on(conn.EVENT_DISCONNECTION, dropped)

        dev.on(dev.EVENT_CONNECTION, connected)
        await asyncio.wait_for(dev.power_on(), 9)
        require(
            dev.static_address == self.address == dev.random_address
            and dev.public_address.address_bytes != self.address.address_bytes
        )
        require(not dev.classic_enabled and not dev.le_privacy_enabled and self.address.is_static)
        self.status("Virtual controller ready")

    def good(self, conn):
        return (
            not self.local
            and self.link is conn
            and conn is not None
            and conn.handle in self.dev.connections
            and conn.peer_address == self.peer
            and conn.self_address == self.address
            and conn.sc
            and conn.is_encrypted
            and conn.authenticated
        )

    def gatt(self):
        from bumble import gatt, att

        c = gatt.Characteristic
        p = att.Attribute.Permissions
        read = p.READABLE | p.READ_REQUIRES_AUTHENTICATION | p.READ_REQUIRES_ENCRYPTION
        write = p.WRITEABLE | p.WRITE_REQUIRES_AUTHENTICATION | p.WRITE_REQUIRES_ENCRYPTION

        def info(conn):
            if self.good(conn) and self.up.valid() and not self.sealed:
                return self.up.metadata
            raise att.ATT_Error(2)

        def receive(conn, data):
            if not self.good(conn) or not self.subscribed:
                raise att.ATT_Error(3)
            if self.sealed:
                # Look only for first-frame and protocol headers. Never assemble,
                # keep, reply to, or forward the body of a follow-up.
                if self.exposed and not self.blocked.done():
                    ok = (
                        len(data) >= 12
                        and data[:2] == b"D\x01"
                        and data[4:6] == b"\0\0"
                        and data[8:12] == b"DAS1"
                    )
                    self.blocked.set_result(ok)
                raise att.ATT_Error(3)
            try:
                require(self.up.valid())
                body = self.assembler.put(bytes(data))
                if body is not None:
                    self.sealed = True
                    rid = wire.request(body)
                    self.incoming.set_result((body, rid))
            except Exception:
                self.sealed = True
                if not self.incoming.done():
                    self.incoming.set_exception(Rejected())
                raise att.ATT_Error(3) from None

        def subscribed(conn, notify, indicate):
            self.subscribed = self.good(conn) and indicate and not notify
            self.status(
                "Virtual indications enabled" if self.subscribed else "Virtual subscription refused"
            )

        self.tx = c(TX, c.INDICATE, p(0))
        self.tx.on(c.EVENT_SUBSCRIPTION, subscribed)
        self.tx.descriptors = [
            gatt.Descriptor(
                gatt.GATT_CLIENT_CHARACTERISTIC_CONFIGURATION_DESCRIPTOR,
                read | write,
                self.dev.gatt_server.make_descriptor_value(self.tx),
            )
        ]
        self.dev.add_service(
            gatt.Service(
                SERVICE,
                [
                    c(INFO, c.READ, read, gatt.CharacteristicValue(read=info)),
                    c(RX, c.WRITE, write, gatt.CharacteristicValue(write=receive)),
                    self.tx,
                ],
            )
        )

    async def advertise(self):
        from bumble import hci

        field = bytes([len(self.name) + 1, 9]) + self.name.encode("ascii")
        service = b"\x11\x07" + bytes.fromhex(SERVICE.replace("-", ""))[::-1]
        adv = b"\x02\x01\x06" + (field if self.local else service)
        await asyncio.wait_for(
            self.dev.start_advertising(
                own_address_type=hci.OwnAddressType.RANDOM,
                auto_restart=False,
                advertising_data=adv,
                scan_response_data=service if self.local else field,
            ),
            5,
        )
        self.status("Virtual pairing only" if self.local else "Open Remote")

    async def enrollment(self):
        await self.advertise()
        require(await asyncio.wait_for(self.paired, 66))
        await self.saved()
        self.status("Virtual bond saved")
        await asyncio.sleep(1.7)

    async def exchange(self, channel):
        u = self.up
        try:
            await u.connect(channel)
            require(u.valid())
            replies = wire.Single(1024)
            result = self.loop.create_future()

            def ondata(part):
                if result.done():
                    return
                try:
                    require(self.sealed and u.valid())
                    val = replies.put(bytes(part))
                    if val is not None:
                        result.set_result(val)
                except Exception:
                    result.set_exception(Rejected())

            self.status("Subscribing to player")
            await asyncio.wait_for(u.tx.subscribe(ondata, prefer_notify=False), 6)
            await self.advertise()
            body, rid = await asyncio.wait_for(self.incoming, 31)
            require(self.sealed and self.good(self.link) and u.valid() and self.subscribed)
            self.status("Remote HELLO validated")
            require(rid == wire.request(body))
            capacity = min(u.mtu - 3, u.dev.host.le_acl_packet_queue.max_packet_size - 7, 244)
            for piece in wire.split(body, capacity, self.assembler.key[0]):
                require(u.valid() and self.good(self.link))
                await asyncio.wait_for(u.rx.write_value(piece, with_response=True), 4)
            self.status("One HELLO sent")
            answer = await asyncio.wait_for(result, 8)
            wire.reply(answer, rid, direct=self.direct)
            require(u.valid() and not u.pair_attempt)
            self.status("Matched player HELLO")
            await asyncio.sleep(0.22)
        finally:
            await u.close()
        require(
            u.conn.handle not in u.dev.connections
            and not u.pair_attempt
            and u.snapshot() == u.original
        )
        self.status("Player closed before reply")
        for part in wire.split(answer, min(512, self.link.att_mtu - 3), replies.key[0]):
            require(self.good(self.link) and self.subscribed)
            self.exposed = True
            await asyncio.wait_for(self.dev.indicate_subscriber(self.link, self.tx, part), 6)
        self.status("Remote confirmed indications")
        if not self.direct:
            require(await asyncio.wait_for(self.blocked, 9))
            self.status("DAS1 followup denied locally")
            await asyncio.sleep(0.45)
        else:
            require(await self.ui.receive(18) == "END" and not self.blocked.done())
            self.status("Direct screen only")
        require(self.digest() == self.before)

    async def close(self):
        if hasattr(self, "dev"):
            with contextlib.suppress(Exception):
                if self.dev.is_advertising:
                    await asyncio.wait_for(self.dev.stop_advertising(), 2)
                if self.link and self.link.handle in self.dev.connections:
                    await asyncio.wait_for(self.link.disconnect(), 3)
                await asyncio.wait_for(self.dev.power_off(), 2)
        if hasattr(self, "transport"):
            self.transport.close()


async def job(ui, root, chan, target, guest, mode):
    require(mode in ("local", "relay", "loop") and guest != target)
    await ui.listen(chan)
    up = Returning(ui, root, target)
    await up.init()
    a = Accessory(up, guest, mode)
    try:
        await a.setup(chan)
        if a.local:
            await a.enrollment()
        else:
            await a.exchange(chan)
    finally:
        await a.close()
    require(up.snapshot() == up.original and not up.pair_attempt)
    ui.send("Passed")


async def main(*args):
    asyncio.get_running_loop().set_exception_handler(lambda *args: None)
    ui = Report()
    try:
        await asyncio.wait_for(job(ui, *args), 125)
    except BaseException as err:
        with contextlib.suppress(Exception):
            code = type(err).__name__
            if code in ("ATT_Error", "ATTError"):
                code += " " + str(int(err.error_code))
            if isinstance(err, ImportError) and err.name and re.fullmatch(r"[\w.]+", err.name):
                code += " " + err.name
            tb = err.__traceback__
            where = ""
            while tb is not None:
                filename = os.path.basename(tb.tb_frame.f_code.co_filename)
                if filename in ("circuit.py", "returning.py", "onehello.py"):
                    where = filename.split(".")[0] + " " + str(tb.tb_lineno)
                tb = tb.tb_next
            ui.send("Failed " + code + " " + where)
    finally:
        await ui.finish()


def run(*args):
    os.umask(0o077)
    asyncio.run(main(*args))
