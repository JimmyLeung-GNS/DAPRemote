"""Optional read-only comparison of local WAV files and a player's shared FLACs.

Only exact PCM matches can contribute another set of playback tags. No mobile
audio payload, artwork, lyric text, private paths or album ranking is needed.
"""
from collections import Counter, defaultdict
import hashlib
import os
from pathlib import PurePosixPath
import re
import shlex
import stat
import struct
import subprocess


def _local_file(root, path):
    for folder in (root, *(root / q for q in reversed(path.relative_to(root).parents[:-1]))):
        info = folder.lstat()
        if not stat.S_ISDIR(info.st_mode) or getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
            raise ValueError("local music changed during comparison")
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
        raise ValueError("local music changed during comparison")


class UsbMusic:
    """One selected USB connection, scoped to ordinary files below Music."""

    def __init__(self, transport):
        if type(transport) is not int or not 0 < transport <= 2**63 - 1:
            raise ValueError("choose a current USB transport number")
        self.transport = str(transport)
        self.endpoint = self._endpoint()
        self.paths = set()

    @staticmethod
    def _adb(*args):
        try:
            return subprocess.run(["adb", *args], capture_output=True, check=True, timeout=30).stdout
        except (OSError, subprocess.SubprocessError):
            raise ValueError("could not read the selected USB player") from None

    def _endpoint(self):
        rows = self._adb("devices", "-l").decode("utf-8", "replace").splitlines()
        selected = [s.split() for s in rows if "transport_id:" + self.transport in s.split()]
        if len(selected) != 1 or len(selected[0]) < 3 or selected[0][1] != "device":
            raise ValueError("list the current USB players and select one authorized transport")
        serial = selected[0][0]
        if (":" in serial or serial.startswith("emulator-") or "_adb-" in serial
                or b"adb" not in self._shell("getprop sys.usb.state").strip().split(b",")):
            raise ValueError("a physical USB connection is required")
        return serial

    def _shell(self, command):
        return self._adb("-t", self.transport, "exec-out", command)

    @staticmethod
    def _regular(name):
        path = PurePosixPath(name)
        return (path.as_posix() == name and not path.is_absolute() and 3 <= len(path.parts) <= 4
                and path.suffix.lower() == ".flac"
                and all(not part.startswith(".") and not re.search(r"[\x00-\x1f\x7f\\]", part)
                        and part.casefold() not in {"android", "apple music", "applemusic",
                                                   "com.apple.android.music"}
                        and "backup" not in part.casefold() for part in path.parts))

    def list(self, artists):
        self.paths.clear()
        if self._endpoint() != self.endpoint:
            raise ValueError("player changed during comparison")
        data = self._shell(
            r"test ! -L /sdcard/Music && cd /sdcard/Music && find . -maxdepth 4 \( -name '.*' ! -name . -o -iname Android "
            r"-o -iname 'Apple Music' -o -iname AppleMusic -o -iname com.apple.android.music "
            r"-o -iname '*backup*' \) -prune -o -type f -iname '*.flac' -print0 && echo OK")
        files = data.split(b"\0")
        if files[-1].strip() != b"OK" or len(files) > 10001:
            raise ValueError("incomplete Music folder listing or too many FLAC files")
        seen = set()
        for raw in files[:-1]:
            if not raw.startswith(b"./"):
                raise ValueError("unexpected Music folder entry")
            try:
                name = raw[2:].decode("utf-8")
            except UnicodeError:
                raise ValueError("invalid Music folder name") from None
            if self._regular(name):
                path = PurePosixPath(name)
                if path.parts[0] in artists:
                    if path in seen:
                        raise ValueError("duplicate player entry during comparison")
                    seen.add(path)
        self.paths = seen
        return sorted(self.paths)

    def read(self, path, offset, length):
        if (path not in self.paths or type(offset) is not int or type(length) is not int
                or not 0 <= offset <= 32 * 1024 * 1024 or not 0 < length <= 65536):
            raise ValueError("invalid FLAC metadata range")
        parents = [path, *path.parents[:-1]]
        checks = " && ".join("test ! -L " + shlex.quote("./" + str(p)) for p in parents)
        quoted = shlex.quote("./" + str(path))
        data = self._shell(f"test ! -L /sdcard/Music && cd /sdcard/Music && {checks} && test -f {quoted} && "
                           f"dd if={quoted} bs=65536 iflag=skip_bytes,count_bytes "
                           f"skip={offset} count={length} status=none")
        if len(data) != length:
            raise ValueError("incomplete player FLAC metadata")
        return data


def _streaminfo(header, *, concert=False):
    if (len(header) != 42 or header[:4] != b"fLaC" or (header[4] & 127) != 0
            or int.from_bytes(header[5:8], "big") != 34):
        return None
    packed = int.from_bytes(header[18:26], "big")
    rate = packed >> 44
    frames = packed & ((1 << 36) - 1)
    if not rate or not frames or not any(header[-16:]):
        return None
    # The normal path accepts only whole milliseconds. Concert comparisons
    # use the nearest player millisecond and reject exact half-way ties.
    remainder = frames * 1000 % rate
    if remainder and (not concert or remainder * 2 == rate):
        return None
    return rate, 1 + ((packed >> 41) & 7), 1 + ((packed >> 36) & 31), frames, header[-16:]


def _credits(raw):
    """Reject incomplete fields and ambiguous credits. Skip all other tags."""
    pos = 0

    def take(n):
        nonlocal pos
        if n < 0 or pos + n > len(raw):
            raise ValueError("truncated FLAC tag")
        pos += n
        return raw[pos - n:pos]

    def size():
        return int.from_bytes(take(4), "little")

    try:
        take(size())
        count = size()
        if count > 1024:
            return None
        tags = {}
        for _ in range(count):
            key, separator, data = take(size()).partition(b"=")
            key = key.upper()
            if key not in (b"TITLE", b"ARTIST", b"ALBUM"):
                continue
            value = data.decode("utf-8")
            if (not separator or key in tags or not value.strip() or value != value.strip()
                    or len(value.encode("utf-16-le")) > 1024 or re.search(r"[\x00-\x1f\x7f]", value)):
                return None
            tags[key] = value
        if pos == len(raw) and len(tags) == 3:
            return tags[b"TITLE"], tags[b"ARTIST"], tags[b"ALBUM"]
    except ValueError:
        pass
    return None


def _read_tags(player, path, header):
    offset = 42
    found = None
    last = header[4] & 128
    for _ in range(32):
        if last:
            return found
        if offset > 32 * 1024 * 1024:
            break
        block = player.read(path, offset, 4)
        last = block[0] & 128
        kind = block[0] & 127
        length = int.from_bytes(block[1:], "big")
        offset += 4
        if kind == 0 or kind > 6:
            break
        if kind == 4:
            if found or not 8 <= length <= 65536 or offset > 32 * 1024 * 1024:
                break
            found = _credits(player.read(path, offset, length))
            if not found:
                break
        offset += length
    return None


def _pcm_format(raw):
    # WAVE_FORMAT_PCM and its extensible equivalent. Do not reinterpret
    # padded 20-bit audio, float samples or a nonstandard channel layout.
    if len(raw) not in (16, 18, 40):
        return None
    kind, channels, rate, speed, stride, bits = struct.unpack_from("<HHIIHH", raw)
    if (channels not in (1, 2) or not rate or bits not in (16, 24, 32)
            or stride * 8 != channels * bits or speed != rate * stride):
        return None
    if kind == 1:
        if len(raw) != 16 and raw[16:] != bytes(2):
            return None
    elif kind == 65534 and len(raw) == 40:
        size, valid, mask = struct.unpack_from("<HHI", raw, 16)
        if (size != 22 or valid != bits or mask not in (0, 4 if channels == 1 else 3)
                or raw[24:] != bytes.fromhex("0100000000001000800000aa00389b71")):
            return None
    else:
        return None
    return rate, channels, bits, stride


def _wave_layout(path):
    # FLAC's STREAMINFO checksum covers little-endian, interleaved PCM.
    # Bound the RIFF walk and reject partial, repeated or ambiguous data
    # chunks. Python before 3.12 skips WAVE_FORMAT_EXTENSIBLE entirely.
    with path.open("rb") as stream:
        size = os.fstat(stream.fileno()).st_size
        h = stream.read(12)
        if (h[:4] != b"RIFF" or h[8:] != b"WAVE" or int.from_bytes(h[4:8], "little") + 8 != size):
            return None
        fmt = start = length = None
        for _ in range(128):
            if stream.tell() == size:
                break
            header = stream.read(8)
            if len(header) != 8:
                return None
            kind, n = struct.unpack("<4sI", header)
            end = stream.tell() + n + n % 2
            if end > size:
                return None
            if kind == b"fmt ":
                if fmt is not None or n > 40:
                    return None
                fmt = _pcm_format(stream.read(n))
                if not fmt:
                    return None
            if kind == b"data":
                if fmt is None or start is not None or not n or n % fmt[3]:
                    return None
                start, length = stream.tell(), n
            stream.seek(end)
        if start is None or stream.tell() != size:
            return None
        return (*fmt[:3], length // fmt[3]), start, fmt[3]


def _checksum(root, spans):
    digest = hashlib.md5(usedforsecurity=False)
    for path, start, length in spans:
        _local_file(root, path)
        with path.open("rb") as stream:
            stream.seek(start)
            while length:
                piece = stream.read(min(length, 262144))
                if not piece:
                    raise ValueError("local music changed during comparison")
                digest.update(piece)
                length -= len(piece)
    return digest.digest()


def _duration(signature):
    rate, _, _, frames, _ = signature
    return (frames * 1000 + rate // 2) // rate


def _snapshot(player, artists, lengths, concert):
    found = {}
    for path in player.list(artists):
        header = player.read(path, 0, 42)
        signature = _streaminfo(header, concert=concert)
        if signature and (path.parts[0], _duration(signature)) in lengths:
            found[path] = header
    return found


def _same_title(local_title, tags):
    """A checksum cannot resolve a mislabeled concert rip on its own."""
    title, artist, album = tags
    if local_title == title:
        return True
    # Some rips append ' (Artist …「Concert」…)' to every song. Require
    # both the full artist and the entire quoted concert to be corroborated.
    name, sep, caption = local_title.rpartition(" (")
    if not sep or (name != title and not (
            re.fullmatch(r"MC[0-9]+", name) and title == "MC " + name[2:])):
        return False
    credit = re.fullmatch(r"([^「」()]+)「([^「」()]+)」[^「」()]*\)", caption)
    if not credit or not re.search(r"(?<!\w)" + re.escape(artist) + r"(?!\w)", credit[1]):
        return False
    event = credit[2]
    return album == event or bool(re.fullmatch(re.escape(event) + r" \([^()]+\)", album))


def _event_suffix(key, tags):
    """Require an explicit concert label on both editions, including the artist."""
    title, artist, album = tags
    name, credit, collection, _ = key
    if artist != credit or title == name:
        return None
    if _same_title(name, tags):
        return name[name.rindex(" ("):]
    # "Song -Session-" from "Artist - Session (Blu-ray Rip)" vs.
    # "Song (Session)" on "Session". All three labels must corroborate it.
    prefix, sep, caption = title.rpartition(" (")
    if not prefix or not sep or "(" in album or ")" in album or caption != album + ")":
        return None
    suffix = " -" + album + "-"
    label = artist + " - " + album
    if name == prefix + suffix and collection in (label, label + " (Blu-ray Rip)"):
        return suffix
    return None


def _number(path):
    # One or two fields, with no crossing between adjacent discs.
    match = re.fullmatch(r"(?:(\d{1,3})[-_])?(\d{2})(?:[-_.]|\s).+", path.stem)
    if match and int(match[2]) > 0:
        return (int(match[1]) if match[1] else None, int(match[2]))
    return None


class _Concert:
    """Read at most two extra milliseconds from each verified WAV neighbor."""

    def __init__(self, root, adjacent):
        self.root = root
        self.adjacent = adjacent
        self.folders = {}
        self.layouts = {}
        self.representatives = {}

    def _listing(self, folder):
        indexes = defaultdict(list)
        for path in folder.iterdir():
            if path.suffix.lower() == ".wav" and (number := _number(path)):
                indexes[number].append(path)
        return {number: sorted(paths) for number, paths in indexes.items()}

    def recheck(self):
        for folder, listing in self.folders.items():
            _local_file(self.root, self.representatives[folder])
            if self._listing(folder) != listing:
                raise ValueError("numbered concert files changed during comparison")

    def _piece(self, folder, disc, track, key, suffix, fmt):
        files = self.folders[folder].get((disc, track), ())
        if len(files) != 1:
            return None
        path = files[0]
        tags = self.adjacent.get(path)
        if not tags or tags[1:3] != key[1:3] or not tags[0].endswith(suffix):
            return None
        if path not in self.layouts:
            _local_file(self.root, path)
            self.layouts[path] = _wave_layout(path)
        layout = self.layouts[path]
        if not layout or layout[0][:3] != fmt or layout[0][3] * 1000 != tags[3] * fmt[0]:
            return None
        return path, layout[1], layout[0][3], layout[2]

    def verifies(self, path, key, suffix, signature):
        number = _number(path)
        rate, channels, bits, total, checksum = signature
        if not number or rate % 1000:
            return False
        folder = path.parent
        _local_file(self.root, path)
        if folder not in self.folders:
            self.folders[folder] = self._listing(folder)
            self.representatives[folder] = path
        disc, track = number
        fmt = rate, channels, bits

        def part(delta):
            return self._piece(folder, disc, track + delta, key, suffix, fmt)

        current = part(0)
        if not current or current[0] != path:
            return False
        _, start, frames, stride = current
        step = rate // 1000
        if abs(total - frames) > 2 * step:
            return False
        # Check every permitted start, not just the first that matches.
        # Repeated/silent boundaries can give more than one answer.
        matches = 0
        for shift in (0, step, -step, 2 * step, -2 * step):
            end = total + shift - frames
            if abs(end) > 2 * step:
                continue
            spans = []
            if shift < 0:
                previous = part(-1)
                if not previous or previous[2] < -shift:
                    continue
                p, offset, count, _ = previous
                spans.append((p, offset + (count + shift) * stride, -shift * stride))
            first = max(0, shift)
            count = min(frames, shift + total) - first
            if count <= 0:
                continue
            spans.append((path, start + first * stride, count * stride))
            if end > 0:
                following = part(1)
                if not following or following[2] < end:
                    continue
                spans.append((following[0], following[1], end * stride))
            if _checksum(self.root, spans) == checksum:
                matches += 1
        return matches == 1


def alternatives(root, recordings, player, matches_title, *, adjacent=None):
    """Yield only unique, independently tagged copies. Keep ordinary entries intact."""
    candidates = {key: p for key, p in recordings.items()
                  if p.relative_to(root).parts[0] == key[1]}
    if not candidates:
        return []
    artists = {k[1] for k in candidates}
    lengths = {(k[1], k[3]) for k in candidates}
    concert = _Concert(root, adjacent) if adjacent is not None else None
    # Only expand the header check for named concert cuts. All recording
    # comparisons below use the exact sample count and full PCM checksum.
    slots = defaultdict(list)
    if concert:
        for key, path in candidates.items():
            if _number(path) and ("「" in key[0] or key[0].endswith("-")):
                for delta in range(-2, 3):
                    slots[key[1], key[3] + delta].append(key)
        lengths.update(slots)
    headers = _snapshot(player, artists, lengths, bool(concert))
    signatures = {path: _streaminfo(header, concert=bool(concert)) for path, header in headers.items()}
    copies = Counter(signatures.values())
    whole = {p for p, s in signatures.items() if s[3] * 1000 % s[0] == 0}
    formats = {signatures[p][:4] for p in whole}
    available = {(p.parts[0], _duration(signatures[p])) for p in whole}
    local = defaultdict(list)
    for key, path in candidates.items():
        if (key[1], key[3]) not in available:
            continue
        _local_file(root, path)
        layout = _wave_layout(path)
        if layout and layout[0] in formats:
            shape, start, stride = layout
            checksum = _checksum(root, [(path, start, shape[3] * stride)])
            local[(*shape, checksum)].append(key)
    # Also count a different audio stream with the same playback tags,
    # even when that other stream has no LRC on this computer.
    tags_by_path = {p: _read_tags(player, p, header) for p, header in headers.items()}
    identities = Counter((*tags, _duration(signatures[p]))
                         for p, tags in tags_by_path.items() if tags)
    pending = []
    extra = []
    for path, signature in signatures.items():
        tags = tags_by_path[path]
        if copies[signature] != 1 or not tags or tags[1] != path.parts[0]:
            continue
        target = (*tags, _duration(signature))
        if identities[target] != 1 or not matches_title(path.stem, tags[0], tags[1]):
            continue
        exact = local.get(signature, ())
        if exact:
            source = exact[0]
            if (len(exact) == 1 and target != source and tags[1] == source[1]
                    and target[3] == source[3] and _same_title(source[0], tags)):
                pending.append((target, source, False))
            # Do not rescue a duplicate or mislabelled exact recording.
            continue
        if concert:
            options = [(key, suffix) for key in slots[tags[1], target[3]]
                       if (suffix := _event_suffix(key, tags))]
            if len(options) == 1:
                key, suffix = options[0]
                if concert.verifies(candidates[key], key, suffix, signature):
                    extra.append((target, key, True))
    if _snapshot(player, artists, lengths, bool(concert)) != headers or any(
            _read_tags(player, path, headers[path]) != tags for path, tags in tags_by_path.items()):
        raise ValueError("player recordings changed during comparison")
    if concert:
        concert.recheck()
    return pending + extra
