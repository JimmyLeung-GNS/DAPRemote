"""Private collection checks with synthetic silence and metadata, no device."""
import hashlib
import struct
from pathlib import Path, PurePosixPath
import tempfile
from unittest import TestCase
from unittest.mock import patch
import wave

import prepare_offline_lyrics as tool
import player_flac_editions as flac

SOURCE = ("New name (Artist「Other album」)", "Artist", "Album", 5000)
TARGET = ("New name", "Artist", "Other album", 5000)
PATH = PurePosixPath("Artist/Second edition/01. New name.flac")
FRAMES = 40000
SILENCE = bytes(FRAMES * 4)
DOCUMENT = "\n".join(f"[00:0{i}.00]Marker {i}" for i in range(5))


def block(kind, data, final=False):
    return bytes([kind + (128 if final else 0)]) + len(data).to_bytes(3, "big") + data


def fixture(*, title=TARGET[0], artist=TARGET[1], album=TARGET[2], other=(), digest=None,
            bits=16, frames=FRAMES, rate=8000, channels=2, before=b"", end=True):
    fields = [f"TITLE={title}", f"ARTIST={artist}", f"ALBUM={album}", *other]
    data = bytes(4) + len(fields).to_bytes(4, "little")
    for field in fields:
        raw = field.encode()
        data += len(raw).to_bytes(4, "little") + raw
    packed = (rate << 44) | ((channels - 1) << 41) | ((bits - 1) << 36) | frames
    info = (bytes(10) + packed.to_bytes(8, "big") +
            (digest if digest is not None else hashlib.md5(SILENCE, usedforsecurity=False).digest()))
    return b"fLaC" + block(0, info) + before + block(4, data, end)


class Player:
    def __init__(self, files, on_list=None):
        self.files = files
        self.on_list = on_list
        self.calls = []
        self.lists = 0

    def list(self, artists):
        self.lists += 1
        if self.on_list:
            self.on_list(self)
        return [p for p in self.files if p.parts[0] in artists]

    def read(self, path, start, count):
        self.calls.append((start, count))
        data = self.files[path][start:start + count]
        if len(data) != count:
            raise ValueError("short read")
        return data


class Recordings(TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.audio = self.record("New name (Artist「Other album」)")
        self.lrc = self.audio.with_suffix(".lrc")

    def record(self, title, text=DOCUMENT):
        path = self.root / "Artist" / "Album" / (title + ".wav")
        path.parent.mkdir(parents=True, exist_ok=True)
        with wave.open(str(path), "wb") as stream:
            stream.setparams((2, 2, 8000, 0, "NONE", "NONE"))
            stream.writeframes(SILENCE)
        path.with_suffix(".lrc").write_text(text, encoding="utf8")
        return path

    def scan(self, data=None, **kwargs):
        player = data if isinstance(data, Player) else Player({PATH: data or fixture()})
        return tool.collect(self.root, lambda p: (p.stem, *SOURCE[1:]), player=player, **kwargs)

    def test_retitled_edition_uses_its_own_exact_tags_without_copying_audio_or_paths(self):
        source = self.audio.read_bytes()
        player = Player({PATH: fixture(before=block(6, bytes(9000)))})
        rows, counts = self.scan(player)
        self.assertEqual(counts["ready for phone validation"], 1)
        self.assertEqual(counts["verified player FLAC aliases"], 1)
        self.assertEqual([(r["title"], r["artist"], r["album"], r["durationMs"])
                          for r in rows], [SOURCE, TARGET])
        self.assertEqual(rows[0]["lrc"], rows[1]["lrc"])
        self.assertNotIn(b"Second edition", tool.encode(rows))
        self.assertEqual(set(rows[1]), {"title", "artist", "album", "durationMs", "lrc"})
        self.assertEqual(source, self.audio.read_bytes())
        self.assertEqual(player.lists, 2)
        self.assertNotIn((46, 9000), player.calls)
        self.assertTrue(all(offset < 46 or offset >= 9046 for offset, _ in player.calls))

    def test_same_audio_and_artist_with_unrelated_or_unproven_title_is_not_a_match(self):
        for name in ("Different", "New name (Live)", "New name (Artist「Other」)",
                     "New name (Artist「Other album」) Encore", "New name (Artist「Other album」Extra「X」)",
                     "New name (Guest「Other album」)", "New name 2 (Artist「Other album」)"):
            with self.subTest(title=name):
                path = PATH.with_name(name + ".flac")
                # Both filenames agree with their own tags. The shared checksum
                # must not let one set of words spill into the other title.
                same_audio = self.scan(Player({path: fixture(title=name)}))[0]
                self.assertEqual(len(same_audio), 1)
                self.assertFalse(flac._same_title(name, TARGET[:3]))
                self.assertFalse(flac._same_title(SOURCE[0], (name, *TARGET[1:3])))

    def test_exact_title_or_numbered_mc_with_proven_concert_caption(self):
        self.assertTrue(flac._same_title("New name", TARGET[:3]))
        self.assertTrue(flac._same_title("MC2 (Artist LIVE「Concert」)", ("MC 2", "Artist", "Concert")))
        self.assertTrue(flac._same_title("Name (Artist「Concert」Venue)", ("Name", "Artist", "Concert (Hall)")))
        self.assertFalse(flac._same_title("MC2 (Artist LIVE「Concert」)", ("MC 3", "Artist", "Concert")))
        self.assertFalse(flac._same_title("A B (Artist「Concert」)", ("AB", "Artist", "Concert")))
        self.assertFalse(flac._same_title("A (Artist「Concert」)", ("A", "Artist", "Concert II")))
        self.assertFalse(flac._same_title("Name (Artist「Concert」)", ("Name", "Artist", "Concert ()")))

    def test_ordinary_dry_run_never_uses_a_player(self):
        with patch.object(flac, "alternatives", side_effect=AssertionError):
            self.assertEqual(len(tool.collect(self.root, lambda _: SOURCE)[0]), 1)

    def test_no_match_from_duration_title_or_artist_alone(self):
        for args in (dict(digest=bytes(16)), dict(digest=b"x" * 16), dict(rate=16000, frames=80000),
                     dict(channels=1), dict(bits=24), dict(frames=39999), dict(artist="Artist 2"),
                     dict(album=""), dict(title="Other"), dict(other=("artist=Artist",)),
                     dict(other=("Album=Compilation",)), dict(album="\t"), dict(album=" Album ")):
            with self.subTest(args=args):
                self.assertEqual(len(self.scan(fixture(**args))[0]), 1)

    def test_reject_truncation_bad_signatures_and_duplicate_blocks(self):
        self.assertIsNone(flac._streaminfo(b"broken"))
        self.assertIsNone(flac._streaminfo(b"RIFF" + fixture()[4:42]))
        self.assertIsNone(flac._credits(b"\0" * 4 + b"\xff" * 4))
        self.assertIsNone(flac._credits(fixture()[46:] + b"x"))
        self.assertIsNone(flac._credits(fixture()[46:-1]))
        with self.assertRaisesRegex(ValueError, "short read"):
            self.scan(fixture()[:-3])
        self.assertEqual(len(self.scan(fixture(end=False) + fixture()[42:])[0]), 1)
        self.assertEqual(len(self.scan(fixture(before=block(4, b"x")))[0]), 1)

    def test_distinct_streams_under_the_same_playback_key_are_ambiguous(self):
        other = PurePosixPath("Artist/Another/02. New name.flac")
        for second in [fixture(), fixture(digest=b"a" * 16), fixture(title="Another"), fixture(bits=24)]:
            self.assertEqual(len(self.scan(Player({PATH: fixture(), other: second}))[0]), 1)

    def test_duplicate_local_streams_dont_supply_a_shared_alias(self):
        self.record("Second")
        rows, counts = self.scan()
        self.assertEqual(len(rows), 2)
        self.assertEqual(counts["verified player FLAC aliases"], 0)

    def test_lyric_header_must_also_agree_with_renamed_copy(self):
        self.lrc.write_text("[ti:New name (Artist「Other album」)]\n" + DOCUMENT, encoding="utf-8")
        rows, counts = self.scan()
        self.assertEqual(len(rows), 1)
        self.assertEqual(counts["player aliases with conflicting tags"], 1)

    def test_do_not_override_an_existing_identity_even_if_its_file_is_short(self):
        other = self.record("New name", "[00:01]Brief")
        rows, counts = tool.collect(self.root, lambda p: TARGET if p == other else SOURCE,
                                    player=Player({PATH: fixture()}))
        self.assertEqual(len(rows), 1)
        self.assertEqual(counts["short files requiring review"], 1)
        self.assertEqual(counts["player aliases with conflicting tags"], 1)

    def test_original_recording_kept_when_collection_is_full(self):
        with patch.object(tool, "MAX_SONGS", 1):
            self.assertEqual(len(self.scan()[0]), 1)
        with patch.object(tool, "MAX_SIZE", len(tool.encode(self.scan()[0][:1]))):
            rows, counts = self.scan()
            self.assertEqual(counts["player aliases outside import limits"], 1)
            self.assertEqual(rows[0]["title"], SOURCE[0])

    def test_changes_during_usb_comparison_cancel_the_run(self):
        def replaced(player):
            if player.lists == 2:
                player.files[PATH] = fixture(album="Changed")

        def disappeared(player):
            if player.lists == 2:
                player.files.clear()

        def changed_lrc(player):
            if player.lists == 2:
                self.lrc.write_text("[00:01]Different", encoding="utf-8")

        for callback in (replaced, disappeared, changed_lrc):
            with self.subTest(name=callback.__name__), self.assertRaisesRegex(ValueError, "changed"):
                self.scan(Player({PATH: fixture()}, callback))

    def test_ignore_bad_wave_and_nonordinary_player_names(self):
        for name in ["../x.flac", "/Artist/x.flac", "Artist/../x.flac", "Artist/Folder/.hidden.flac",
                     "Artist/Folder//x.flac", "Artist/Album/x.wav", "Artist/Backup/live.flac",
                     "Artist/Album/Android/file.flac", "Artist/Apple Music/file.flac",
                     "Artist/Album/x\nline.flac", "Artist/Album/disc/other/x.flac"]:
            self.assertFalse(flac.UsbMusic._regular(name), name)
        self.audio.write_bytes(b"RIFF")
        self.assertEqual(len(self.scan()[0]), 1)

    def test_extensible_pcm_and_classic_pcm_require_same_sample_shape(self):
        def chunk(kind, data):
            return kind + struct.pack("<I", len(data)) + data + bytes(len(data) % 2)

        def write(fmt, data, trailing=b""):
            main = b"WAVE" + chunk(b"JUNK", b"123") + chunk(b"fmt ", fmt) + chunk(b"data", data) + trailing
            self.audio.write_bytes(b"RIFF" + struct.pack("<I", len(main)) + main)

        pcm = bytes.fromhex("0100000000001000800000aa00389b71")
        stereo = struct.pack("<HHIIHH", 65534, 2, 8000, 48000, 6, 24)
        extra = struct.pack("<HHI", 22, 24, 3)
        header = stereo + extra + pcm
        frames = b"\x01\x02\x03\xff\x00\x80" * FRAMES
        sig = hashlib.md5(frames, usedforsecurity=False).digest()
        target = fixture(bits=24, digest=sig)
        write(header, frames, chunk(b"LIST", b"end"))
        self.assertEqual(len(self.scan(target)[0]), 2)
        self.assertEqual(len(self.scan(fixture(bits=16, digest=sig))[0]), 1)
        write(struct.pack("<H", 1) + stereo[2:], frames)
        self.assertEqual(len(self.scan(target)[0]), 2)
        for broken in (header[:-2], header[:24] + bytes(16), header[:24] + b"\x03" + pcm[1:],
                       stereo + struct.pack("<HHI", 22, 20, 3) + pcm,
                       stereo + struct.pack("<HHI", 22, 24, 12) + pcm,
                       stereo[:8] + bytes(4) + header[12:]):
            write(broken, frames)
            self.assertEqual(len(self.scan(target)[0]), 1)
        for trailing in [chunk(b"data", frames), chunk(b"fmt ", header), b"abc",
                         b"JUNK" + struct.pack("<I", 200) + bytes(12)]:
            write(header, frames, trailing)
            self.assertEqual(len(self.scan(target)[0]), 1)
        for data in [frames[:-1], frames + b"x", frames + bytes(6)]:
            write(header, data)
            self.assertEqual(len(self.scan(target)[0]), 1)

    def test_truncated_classic_pcm_never_supplies_an_alias(self):
        original = self.audio.read_bytes()
        for broken in (original[:-1], original[:8] + b"wrong", original + b"extra",
                       original[:32] + bytes(2) + original[34:], original[:20] + b"\x03\x00" + original[22:]):
            self.audio.write_bytes(broken)
            self.assertEqual(len(self.scan()[0]), 1)

    def test_usb_listing_boundaries_and_endpoint_changes(self):
        for invalid in (0, -1, 2**64, "7", True):
            with self.assertRaises(ValueError):
                flac.UsbMusic(invalid)
        devices = b"Player device usb:1 model:Test transport_id:7\n"
        def fake(*args):
            if args == ("devices", "-l"):
                return devices
            if args[-1].startswith("getprop "):
                return b"mtp,adb\n"
            return listing
        with patch.object(flac.UsbMusic, "_adb", side_effect=fake):
            player = flac.UsbMusic(7)
            path = b"./Artist/Album/track.flac\0"
            for listing in (path, b"", path + path + b"OK", path + b"error", b"Artist/file.flac\0OK",
                            b"./Artist/Album/\xff.flac\0OK"):
                with self.assertRaises(ValueError):
                    player.list({"Artist"})
                self.assertFalse(player.paths)
            listing = path + b"OK"
            self.assertEqual(player.list({"Artist"}), [PurePosixPath("Artist/Album/track.flac")])
            devices = b"Other device usb:2 model:Test transport_id:7\n"
            with self.assertRaises(ValueError):
                player.list({"Artist"})
            self.assertFalse(player.paths)

    def test_bound_usb_transport_and_only_allow_listed_flac_metadata(self):
        devices = b"Player device usb:1 model:Test transport_id:7\n"
        name = "Artist/Mix/It's here.flac"
        paths = b"./" + name.encode() + b"\0./Other/Folder/s.flac\0OK\n"
        calls = []

        def fake(*args):
            calls.append(args)
            if args == ("devices", "-l"):
                return devices
            self.assertEqual(args[:3], ("-t", "7", "exec-out"))
            if args[-1].startswith("getprop "):
                return b"mtp,adb\n"
            if "find ." in args[-1]:
                return paths
            self.assertIn("test ! -L", args[-1])
            self.assertIn("skip=0 count=42", args[-1])
            return fixture()[:42]

        with patch.object(flac.UsbMusic, "_adb", side_effect=fake):
            player = flac.UsbMusic(7)
            path = PurePosixPath(name)
            self.assertEqual(player.list({"Artist"}), [path])
            self.assertEqual(player.read(path, 0, 42), fixture()[:42])
            count = len(calls)
            for args in [(PATH, 0, 42), (path, -1, 1), (path, 0, 65537), (path, 0, 0), (path, 0.1, 1), (path, True, 1)]:
                with self.assertRaises(ValueError):
                    player.read(*args)
            self.assertEqual(len(calls), count)
            with self.assertRaises(ValueError):
                flac.UsbMusic(6)
            for serial in [b"emulator-5500", b"192.0.2.1:5", b"adb-dev._adb-tls-connect._tcp"]:
                devices = serial + b" device model:Phone transport_id:7\n"
                with self.assertRaises(ValueError):
                    flac.UsbMusic(7)
