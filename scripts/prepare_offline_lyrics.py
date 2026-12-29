#!/usr/bin/env python3
"""Prepare personal timed LRCs using tagged music or a separate LRC folder.

Read-only by default. No network, Apple Music database or tag writes.
The optional --player-transport check reads public FLAC metadata over USB.
The optional new file is private. Do not commit, log or upload it.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import unicodedata


FORMAT = "dx340-lyrics-v1"
MAX_SONGS = 4096
MAX_SIZE = 8 * 1024 * 1024
MAX_LRC = 65536
AUDIO = {".flac", ".wav", ".m4a", ".mp3", ".aif", ".aiff", ".ogg", ".opus"}
_TIME = r"([0-9]{1,3}):([0-5]?[0-9])(?:[.:]([0-9]{1,3}))?"
STAMP = re.compile(r"^\[" + _TIME + r"]")
_WORD_TIME = re.compile("<" + _TIME + ">")
HEADER = re.compile(r"^\[(ti|title|ar|artist|al|album)\s*:\s*([^]]*)]$", re.I)
BAD_TEXT = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\x85\u2028\u2029]")
OFFSET = re.compile(r"^\[offset\s*:\s*([+-]?[0-9]+)\s*]$", re.I)
_LENGTH = re.compile(r"\[length\s*:\s*([0-9]{1,3}):([0-5][0-9])\.([0-9]{3})\s*]", re.I)
_CREDIT = re.compile(r"\[(?:by|au|author|re|ve|la|language|tool|id|kana|tool_version|version|encoder|"
                     r"composer|lyricist|ms|encoding)\s*:[^]]*]", re.I)


def link_or_special(path, *, folder=False):
    info = path.lstat()
    return (not (stat.S_ISDIR if folder else stat.S_ISREG)(info.st_mode)
            or bool(getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT))


def tag(tags, name, alias):
    values = tags.get(name) or tags.get(alias)
    if hasattr(values, "text"):
        values = values.text
    if not isinstance(values, (tuple, list)) or len(values) != 1:
        raise ValueError("expected a single tag")
    value = values[0]
    if (not isinstance(value, str) or not value.strip() or len(value.encode("utf-16-le")) > 1024
            or re.search(r"[\x00-\x1f\x7f]", value)):
        raise ValueError("invalid tag")
    return value


TRACK = re.compile(r"^(?:\d{1,3}([-_])\d{2}\1|\d{1,3}(?:[.-]\s*|\s+-\s+|\s+))")
WINDOWS = re.compile(r'[<>:"/\\|?*]')


def normalize(value):
    return unicodedata.normalize("NFC", value).strip().casefold().replace("’", "'")


def matches_title(stem, title, artist=None):
    """Allow a track prefix and known Windows filename conventions, never a substring."""
    name = normalize(title)
    candidates = {name, WINDOWS.sub("", name).strip(), WINDOWS.sub("_", name),
                  name.replace('"', '”').replace("?", "？")}
    if artist and name:
        # The credit and complete title must both be present. Stripping
        # arbitrary hyphens or parentheses would merge different edits.
        prefix = normalize(artist) + " - "
        candidates.update(prefix + t for t in (name, f"『{name}』", f"「{name}」"))
    candidates.discard("")
    return normalize(stem) in candidates or normalize(TRACK.sub("", stem, count=1)) in candidates


def checked_wave_tags(audio, item, tags):
    """Some WAV files contain GB18030 bytes in ID3 frames marked Latin-1.
    Only accept a reversible, complete alternative corroborated by both the
    full filename and the artist directory. No file or tag is ever rewritten.
    """
    if (audio.suffix.casefold() != ".wav" or matches_title(audio.stem, tags[0])
            or any(getattr(item.get(k), "encoding", None) != 0 for k in ("TIT2", "TPE1", "TALB"))):
        return tags
    try:
        raw = [field.encode("latin1") for field in tags]
        decoded = tuple(b.decode("gb18030") for b in raw)
    except UnicodeError:
        return tags
    title, artist, album = decoded
    if (not re.search(r"[\u3000-\u30ff\u3400-\u9fff]", title) or not matches_title(audio.stem, title)
            or not any(normalize(artist) == normalize(p.name) for p in audio.parents[:4])
            or any(not field.strip() or BAD_TEXT.search(field) for field in decoded)
            or [field.encode("gb18030") for field in decoded] != raw):
        return tags
    return title, artist, album


def metadata_pair(audio):
    from mutagen import File
    item = File(audio, easy=True)
    duration = int(item.info.length * 1000 + .5)
    if not 1000 <= duration <= 86400000:
        raise ValueError("invalid duration")
    tags = tag(item, "title", "TIT2"), tag(item, "artist", "TPE1"), tag(item, "album", "TALB")
    corrected = (*checked_wave_tags(audio, item, tags), duration)
    return corrected, (*tags, duration)


def metadata(audio):
    return metadata_pair(audio)[0]


def legacy_match(original, corrected):
    """Require a byte-for-byte inverse for each field of the same WAV."""
    if original == corrected or original[3] != corrected[3]:
        return False
    try:
        return all(old.encode("latin1") == new.encode("gb18030")
                   for old, new in zip(original[:3], corrected[:3]))
    except UnicodeError:
        return False


def _decode_lrc(raw):
    if not 0 < len(raw) <= MAX_LRC:
        return None
    try:
        text = raw.decode("utf-16" if raw.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8-sig")
    except UnicodeError:
        return None
    if not BAD_TEXT.search(text) and len(text.encode("utf-8")) <= MAX_LRC:
        return text
    return None


def _millis(match):
    return (int(match[1]) * 60000 + int(match[2]) * 1000
            + int(((match[3] or "") + "000")[:3]))


def _timed_line(line):
    """Match LyricDocument.parse, including a leading enhanced LRC word timestamp."""
    times = []
    while True:
        word = not times and _WORD_TIME.match(line)
        match = word or STAMP.match(line)
        if not match:
            break
        if len(times) >= 600:
            return [], "", 0
        times.append(_millis(match))
        line = line[match.end():].lstrip()
        if word:
            break
    latest = max((_millis(mark) for mark in _WORD_TIME.finditer(line)), default=0)
    return times, _WORD_TIME.sub("", line).strip(), latest


def check_text(raw, recording):
    text = _decode_lrc(raw)
    if not text:
        return None
    title, artist, album, duration = recording
    expected = dict(ti=title, title=title, ar=artist, artist=artist, al=album, album=album)
    cue_count = 0
    groups = defaultdict(dict)
    offset = None
    end = 0
    for row in text.splitlines():
        line = row.strip()
        if not line:
            continue
        if match := HEADER.fullmatch(line):
            if match[2].strip() and match[2].strip() != expected[match[1].lower()]:
                return None
            continue
        if match := OFFSET.fullmatch(line):
            if len(match[1]) > 6 or offset is not None:
                return None
            offset = int(match[1])
            if abs(offset) > 60000:
                return None
            continue
        # A label the phone does not recognise is untimed text, not metadata.
        if _CREDIT.fullmatch(line) or re.fullmatch(r"\[length\s*:[^]]*]", line, re.I):
            continue
        times, words, latest = _timed_line(line)
        cue_count += len(times)
        if not times or cue_count > 600 or len(words.encode("utf-16-le")) > 1536:
            return None
        end = max(end, latest, *times)
        for at in times:
            values = groups[at]  # Keep instrumental rests in the timeline.
            if words:
                values[words] = None
    offset = offset or 0
    if end - offset > duration:
        return None
    shown = set()
    for at, values in sorted(groups.items()):
        moment = max(0, at - offset)
        # Adjusting the offset can collapse several lines to zero. A rest
        # can be superseded, but losing visible text forces plain display.
        if moment in shown or len("\n".join(list(values)[1:]).encode("utf-16-le")) > 1536:
            return None
        if values:
            shown.add(moment)
    return (text, len(shown)) if shown else None


def _repeats_one_line(text):
    """Do not mistake many timestamps or word markers for many lines of content."""
    first = None
    for row in text.splitlines():
        line = row.strip()
        if not STAMP.match(line) and not _WORD_TIME.match(line):
            continue
        words = normalize(" ".join(_timed_line(line)[1].split()))
        if words:
            if first is not None and first != words:
                return False
            first = words
    return True


def fingerprint(path):
    st = path.stat()
    return st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns


def _token(path, data):
    # Bind approval to one exact file, including its contents. A copied or
    # subsequently edited one-line cue has not been reviewed.
    return hashlib.sha256(os.fsencode(os.path.normcase(os.path.abspath(path)))
                          + b"\0" + data).hexdigest()


def review_token(path):
    path = Path(path)
    if path.suffix.lower() != ".lrc" or link_or_special(path):
        raise ValueError("choose one regular .lrc file to review")
    with path.open("rb") as stream:
        return _token(path, stream.read(MAX_LRC + 1))


def _stem(path):
    return unicodedata.normalize("NFC", path.stem).casefold()


def _recheck(root, pairs):
    # A later recording can take long enough to scan that an earlier edit
    # has finished meanwhile. List each parent again and re-read the small
    # sidecar. Never re-open a folder or file that has become a link.
    change = "source files changed during the check, please run it again"
    if link_or_special(root, folder=True):
        raise ValueError(change)
    siblings = {}
    for audio, before, lyric, stamp, digest in pairs:
        folder = audio.parent
        if folder not in siblings:
            parent = root
            for name in folder.relative_to(root).parts:
                parent = parent / name
                if link_or_special(parent, folder=True):
                    raise ValueError(change)
            siblings[folder] = Counter(_stem(p) for p in folder.iterdir()
                                       if p.suffix.lower() in AUDIO | {".lrc"})
        if (siblings[folder][_stem(audio)] != 2 or link_or_special(audio)
                or link_or_special(lyric) or fingerprint(audio) != before
                or fingerprint(lyric) != stamp or review_token(lyric) != digest):
            raise ValueError(change)


def _reviews(reviewed):
    review = set(reviewed)
    if len(review) != len(reviewed) or not all(re.fullmatch("[a-f0-9]{64}", x) for x in review):
        raise ValueError("invalid or duplicate file review")
    return review


def _eligible(groups, conflicts, counts, tokens, review):
    songs = []
    for identity, copies in sorted(groups.items()):
        if len(copies) != 1:
            counts["duplicate recording"] += len(copies)
            continue
        if identity in conflicts:
            counts["filename and title disagree"] += 1
            continue
        if not copies[0]:
            counts["unusable LRC or conflicting metadata"] += 1
            continue
        text, length = copies[0]
        short = length < 5
        if short or _repeats_one_line(text):
            if tokens[identity] not in review:
                counts["short files requiring review" if short else "repeated text requiring review"] += 1
                continue
            review.remove(tokens[identity])
            counts["reviewed short files" if short else "reviewed repeated files"] += 1
        title, artist, album, duration = identity
        songs.append(dict(title=title, artist=artist, album=album, durationMs=duration, lrc=text))
    counts["ready for phone validation"] = len(songs)
    if review:
        raise ValueError("a reviewed file changed or does not need short or repeated text review")
    return songs


def _standalone_header(raw):
    """Only an explicit, complete player identity. No guesses from the last cue."""
    text = _decode_lrc(raw)
    if not text:
        return None
    labels = {"title": "ti", "artist": "ar", "album": "al"}
    fields = {}
    timed = False
    valid = True
    for row in text.splitlines():
        line = row.strip()
        if not line:
            continue
        if STAMP.match(line) or _WORD_TIME.match(line):
            timed = True
            continue
        if timed:
            # Metadata after a cue makes the standalone identity ambiguous.
            # Retain its key so this copy still invalidates a duplicate.
            valid = False
            continue
        if match := HEADER.fullmatch(line):
            key = match[1].lower()
            key = labels.get(key, key)
            value = match[2].strip()
            if (not value or len(value.encode("utf-16-le")) > 1024
                    or re.search(r"[\x00-\x1f\x7f]", value)):
                return None
        elif match := _LENGTH.fullmatch(line):
            key = "duration"
            value = _millis(match)
            if not 1000 <= value <= 86400000:
                return None
        elif OFFSET.fullmatch(line) or _CREDIT.fullmatch(line):
            continue
        else:
            valid = False
            continue
        if key in fields:
            valid = False
        fields.setdefault(key, value)
    if fields.keys() != {"ti", "ar", "al", "duration"}:
        return None
    return (fields["ti"], fields["ar"], fields["al"], fields["duration"]), valid


def _standalone_listing(root):
    if link_or_special(root, folder=True):
        raise ValueError("choose a local directory without links")
    names = {}
    for file in root.iterdir():
        if file.name.startswith(".") or file.suffix.lower() not in AUDIO | {".lrc"}:
            continue
        if len(names) >= MAX_SONGS * 2:
            raise ValueError("choose a smaller folder of standalone lyric files")
        info = file.lstat()
        names[file.name] = (info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, link_or_special(file))
    return names


def standalone(root, *, reviewed=()):
    """One explicit, non-recursive batch of standalone LRCs, independent of audio tags."""
    review = _reviews(reviewed)
    root = Path(os.path.abspath(root))
    files = _standalone_listing(root)
    siblings = Counter(_stem(Path(name)) for name in files)
    counts = Counter()
    checks = {}
    tokens = {}
    groups = defaultdict(list)
    conflicts = set()
    size = 0
    changed = "standalone files changed during the check, please run it again"
    for name, stamp in sorted(files.items()):
        path = root / name
        if path.suffix.lower() != ".lrc":
            continue
        counts["LRC files"] += 1
        if stamp[-1]:
            counts["links or special files"] += 1
            continue
        if siblings[_stem(path)] != 1:
            counts["missing or ambiguous sibling"] += 1
            continue
        if not 0 < stamp[2] <= MAX_LRC:
            counts["unusable LRC or conflicting metadata"] += 1
            continue
        if link_or_special(root, folder=True) or link_or_special(path) or fingerprint(path) != stamp[:4]:
            raise ValueError(changed)
        with path.open("rb") as stream:
            raw = stream.read(MAX_LRC + 1)
        size += len(raw)
        if counts["LRC files"] > MAX_SONGS or size > MAX_SIZE:
            raise ValueError("choose a smaller folder of standalone lyric files")
        checks[path] = _token(path, raw)
        header = _standalone_header(raw)
        if header is None:
            counts["missing standalone recording details"] += 1
            continue
        key, valid = header
        if not matches_title(path.stem, key[0], key[1]):
            conflicts.add(key)
        tokens[key] = checks[path]
        groups[key].append(check_text(raw, key) if valid else None)
    songs = _eligible(groups, conflicts, counts, tokens, review)
    for path, token in checks.items():
        if link_or_special(root, folder=True) or review_token(path) != token:
            raise ValueError(changed)
    if _standalone_listing(root) != files:
        raise ValueError(changed)
    return songs, counts


def collect(root, read_tags=None, *, reviewed=(), player=None, concert_boundaries=False):
    """No filenames in the result. Reject ambiguous sibling or track names."""
    if concert_boundaries and player is None:
        raise ValueError("--concert-boundaries requires --player-transport")
    review = _reviews(reviewed)
    checks = []
    tokens = {}
    root = Path(os.path.abspath(root))
    if link_or_special(root, folder=True):
        raise ValueError("choose a local directory without links")
    groups = defaultdict(list)
    legacy = defaultdict(list)
    waves = {}
    conflicts = set()
    counts = Counter()

    def on_error(_):
        counts["unreadable folders"] += 1

    for directory, dirs, files in os.walk(root, onerror=on_error, followlinks=False):
        base = Path(directory)
        dirs[:] = sorted(d for d in dirs if not d.startswith(".") and
                         not link_or_special(base / d, folder=True))
        siblings = defaultdict(list)
        for f in sorted(files):
            p = base / f
            if p.suffix.lower() not in AUDIO | {".lrc"} or f.startswith("."):
                continue
            siblings[_stem(p)].append(p)
        for paths in siblings.values():
            lyrics = [p for p in paths if p.suffix.lower() == ".lrc"]
            count = len(lyrics)
            if not count:
                continue
            counts["LRC files"] += count
            if count != 1 or len(paths) != 2:
                counts["missing or ambiguous sibling"] += count
                continue
            lyric = lyrics[0]
            audio = next(p for p in paths if p != lyric)
            try:
                if link_or_special(audio) or link_or_special(lyric):
                    counts["links or special files"] += 1
                    continue
                audio_before = fingerprint(audio)
                if read_tags is None:
                    identity, original = metadata_pair(audio)
                else:
                    identity = read_tags(audio)
                    original = identity
                if not matches_title(lyric.stem, identity[0], identity[1]):
                    # A copied or incorrect title tag is not evidence of the
                    # recording. Never silently resolve a duplicate through it.
                    conflicts.add(identity)
                before = fingerprint(lyric)
                with lyric.open("rb") as stream:
                    data = stream.read(MAX_LRC + 1)
                token = _token(lyric, data)
                checks.append((audio, audio_before, lyric, before, token))
                tokens[identity] = token
                groups[identity].append(check_text(data, identity))
                if player is not None and audio.suffix.lower() == ".wav":
                    waves[identity] = audio
                if audio.suffix.lower() == ".wav" and legacy_match(original, identity):
                    legacy[original].append((identity, check_text(data, original)))
            except ImportError:
                raise
            except Exception:
                counts["unreadable or incomplete tags"] += 1
                continue
            if before != fingerprint(lyric) or audio_before != fingerprint(audio):
                raise ValueError("source files changed during the check, please run it again")
    songs = _eligible(groups, conflicts, counts, tokens, review)
    # Keep both spellings usable without fuzzy matching on a phone. The raw
    # tags come from the same audio, all three verified frames and duration.
    # Never add a colliding key, ignore a conflicting LRC header or drop a
    # canonical entry to make room. Each alias uses a normal v1 index entry.
    if legacy and songs and len(songs) <= MAX_SONGS:
        allowed = {(s["title"], s["artist"], s["album"], s["durationMs"]) for s in songs}
        budget = MAX_SIZE - len(serialize(songs))
        for original, copies in sorted(legacy.items()):
            if original in groups or len(copies) != 1:
                continue
            key, checked = copies[0]
            if key not in allowed or not checked:
                continue
            title, artist, album, duration = original
            row = dict(title=title, artist=artist, album=album, durationMs=duration, lrc=checked[0])
            extra = len(serialize([row])) - len(serialize([])) + 1
            if len(songs) == MAX_SONGS or extra > budget:
                counts["legacy aliases outside import limits"] += 1
                continue
            songs.append(row)
            budget -= extra
            counts["legacy WAV aliases"] += 1
    if player is not None and waves and songs and len(songs) < MAX_SONGS:
        # Keep the normal local-only path independent of USB. Only compare
        # WAV files which passed all normal checks, including duplicates.
        from player_flac_editions import alternatives
        _recheck(root, checks)
        occupied = set(groups) | set(legacy) | conflicts
        budget = MAX_SIZE - len(serialize(songs))
        accepted = {(s["title"], s["artist"], s["album"], s["durationMs"]): s
                    for s in songs[:counts["ready for phone validation"]]}
        audio = {k: f for k, f in waves.items() if k in accepted}
        # Short sidecars cannot supply words without review. Their validated
        # WAV siblings can still verify the last samples of an adjacent song.
        adjacent = None
        if concert_boundaries:
            adjacent = {f: k for k, f in waves.items() if len(groups[k]) == 1 and k not in conflicts}
        for target, source, boundary in alternatives(root, audio, player, matches_title, adjacent=adjacent):
            text = accepted[source]["lrc"]
            if target in occupied or not check_text(text.encode("utf-8"), target):
                counts["player aliases with conflicting tags"] += 1
                continue
            title, artist, album, duration = target
            row = dict(title=title, artist=artist, album=album, durationMs=duration, lrc=text)
            extra = len(serialize([row])) - len(serialize([])) + 1
            if len(songs) == MAX_SONGS or extra > budget:
                counts["player aliases outside import limits"] += 1
                continue
            songs.append(row)
            occupied.add(target)
            budget -= extra
            counts["verified concert boundary aliases" if boundary else "verified player FLAC aliases"] += 1
    _recheck(root, checks)
    return songs, counts


def serialize(songs):
    return json.dumps({"format": FORMAT, "songs": songs}, ensure_ascii=False,
                      separators=(",", ":")).encode("utf-8")


def encode(songs):
    if not 1 <= len(songs) <= MAX_SONGS:
        raise ValueError(f"choose a folder containing 1 to {MAX_SONGS} eligible recordings")
    data = serialize(songs)
    if len(data) > MAX_SIZE:
        raise ValueError("file exceeds 8 MiB, select a smaller folder")
    return data


def write_new(output, data):
    if not output.name.endswith(".dx340-lyrics.json"):
        raise ValueError("use the .dx340-lyrics.json suffix")
    # Never replace an existing file, including a link.
    with open(output, "xb", opener=lambda name, flags: os.open(name, flags, 0o600)) as stream:
        stream.write(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--music", type=Path, help="local folder with tagged audio and LRC siblings")
    source.add_argument("--lyric-folder", type=Path,
                        help="one local folder of standalone LRCs with title, artist, album and exact length headers")
    parser.add_argument("--player-transport", type=int,
                        help="also compare WAV recordings with shared Music FLAC tags on this Android USB transport")
    parser.add_argument("--concert-boundaries", action="store_true",
                        help="check numbered concert tracks with up to 2 ms difference at each cut (requires USB)")
    parser.add_argument("--out", type=Path, help="create one new private .dx340-lyrics.json file")
    parser.add_argument("--reviewed-short", "--reviewed-repeated", type=Path, action="append", default=[],
                        help="include one individually checked short or repetitive .lrc file (repeat per file)")
    args = parser.parse_args()
    try:
        reviewed = [review_token(path) for path in args.reviewed_short]
        if args.lyric_folder is not None:
            if args.player_transport is not None or args.concert_boundaries:
                raise ValueError("--player-transport and --concert-boundaries require --music")
            songs, counts = standalone(args.lyric_folder, reviewed=reviewed)
        else:
            player = None
            if args.player_transport is not None:
                from player_flac_editions import UsbMusic
                player = UsbMusic(args.player_transport)
            songs, counts = collect(args.music, reviewed=reviewed, player=player,
                                    concert_boundaries=args.concert_boundaries)
        print(json.dumps(counts, sort_keys=True))
        data = encode(songs)
        print(f"Collection size {len(data):,} bytes")
        if len(songs) > 2048:
            print("Collections over 2,048 entries require Remote 33 or later on each phone.")
        if args.out is None:
            print("Dry run. No file written.")
        else:
            write_new(args.out, data)
            print("Created one private file. No device was changed.")
    except ImportError:
        parser.error("Mutagen is required to read audio tags. Install it in your Python environment.")
    except FileExistsError:
        parser.error("the chosen output already exists")
    except OSError:
        parser.error("could not read the source or create the new file")
    except ValueError as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
