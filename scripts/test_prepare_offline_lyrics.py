"""Local fixtures only. No audio engine, physical device or network needed."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import prepare_offline_lyrics as tool


CUES = "\n".join(f"[00:0{i}.00]Test {i}" for i in range(5))
SONG = ("Recording", "Artist", "Album", 5000)


class OfflineLyrics(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def pair(self, name="01. Recording", text=CUES):
        (self.root / (name + ".flac")).touch()
        (self.root / (name + ".lrc")).write_bytes(text.encode("utf-8"))

    def scan(self):
        return tool.collect(self.root, lambda _: SONG)

    def test_dry_run_requires_explicit_output_and_leaves_no_paths_in_the_file(self):
        self.pair(text="[ti:Recording]\n" + CUES)
        self.pair("02. Recording", "[00:01]One line")
        self.pair("03. Recording", "[ar:Other]\n" + CUES)
        paths = {p: p.read_bytes() for p in self.root.iterdir()}
        songs, counts = tool.collect(self.root, lambda a: ("Recording", "Artist", a.stem, 5000))
        self.assertEqual(len(songs), 1)
        self.assertEqual(counts["short files requiring review"], 1)
        self.assertEqual(counts["unusable LRC or conflicting metadata"], 1)
        self.assertEqual(paths, {p: p.read_bytes() for p in self.root.iterdir()})
        data = tool.encode(songs)
        parsed = json.loads(data)
        self.assertEqual(parsed["format"], "dx340-lyrics-v1")
        self.assertEqual(set(parsed["songs"][0]), {"artist", "title", "album", "durationMs", "lrc"})
        self.assertNotIn(self.root.name, data.decode("utf8"))
        output = self.root / "mine.dx340-lyrics.json"
        tool.write_new(output, data)
        with self.assertRaises(FileExistsError):
            tool.write_new(output, b"replacement")
        self.assertEqual(output.read_bytes(), data)
        with self.assertRaises(ValueError):
            tool.write_new(self.root / "test.json", data)

    def test_reject_duplicate_recording_even_when_one_lyric_is_wrong(self):
        self.pair()
        self.pair("02. Recording", "No times")
        songs, counts = self.scan()
        self.assertEqual(songs, [])
        self.assertEqual(counts["duplicate recording"], 2)

    def test_no_guess_between_local_versions(self):
        self.pair()
        (self.root / "01. Recording.WAV").touch()
        (self.root / "two.lrc").write_text(CUES, encoding="utf8")
        self.assertEqual(self.scan()[1]["missing or ambiguous sibling"], 2)

    def test_filename_must_agree_even_with_one_sibling(self):
        self.pair("Track name")
        songs, counts = self.scan()
        self.assertEqual((songs, counts["filename and title disagree"]), ([], 1))
        for stem in ["07. What", "1-07-What？", "01_09_What_", "What？"]:
            self.assertTrue(tool.matches_title(stem, "What?"))
        for stem in ["01. What (Encore)", "01 What Mix", "01. Why"]:
            self.assertFalse(tool.matches_title(stem, "What?"))

    def test_artist_prefixed_titles_require_both_exact_labels_and_matching_quotes(self):
        for name in ["Artist - Recording", "03. Artist - 『Recording』",
                     "Artist - 「Recording」", "ArtIst - Recording"]:
            with self.subTest(name=name):
                self.pair(name)
                songs, counts = self.scan()
                self.assertEqual(len(songs), 1)
                self.assertEqual(songs[0]["title"], "Recording")
                for suffix in (".flac", ".lrc"):
                    (self.root / (name + suffix)).unlink()
        for name in ["Art - Recording", "Other - 『Recording』", "Artist - 『Recording」",
                     "Artist - Recording (Live)", "Artist - Recording 2", "Recording - Artist",
                     "Guest Artist - Recording", "Artist - 『Recording』 extra"]:
            self.assertFalse(tool.matches_title(name, "Recording", "Artist"))
        self.assertFalse(tool.matches_title("Artist - Recording", "Recording"))

    def test_legacy_wave_encoding_needs_all_three_frames_and_independent_names(self):
        from types import SimpleNamespace
        tags = ("合図", "歌手", "公演")
        raw = tuple(v.encode("gb18030").decode("latin1") for v in tags)
        frames = {k: SimpleNamespace(encoding=0) for k in ("TIT2", "TPE1", "TALB")}
        checked = tool.checked_wave_tags
        audio = Path("Music/歌手/Live/1-02-合図.WAV")
        self.assertEqual(checked(audio, frames, raw), tags)
        for wrong in [Path("Other/Live/合図.wav"), audio.with_suffix(".flac"),
                      audio.with_name("別.wav"), audio.with_name("合図 (Live).wav")]:
            self.assertEqual(checked(wrong, frames, raw), raw)
        self.assertEqual(checked(audio, frames, tags), tags)
        self.assertEqual(checked(audio, {}, raw), raw)
        frames["TIT2"].encoding = 1
        self.assertEqual(checked(audio, frames, raw), raw)

    def test_legacy_wave_exact_alias_includes_the_original_metadata_only(self):
        proper = ("合図", "歌手", "公演", 5000)
        original = tuple(v.encode("gb18030").decode("latin1") for v in proper[:3]) + (5000,)
        folder = self.root / "歌手" / "公演"
        folder.mkdir(parents=True)
        lrc = folder / "01. 合図.lrc"
        lrc.write_bytes(CUES.encode("utf8"))
        lrc.with_suffix(".wav").touch()

        def scan(raw=original):
            with patch.object(tool, "metadata_pair", return_value=(proper, raw)):
                return tool.collect(self.root)

        def identity(row):
            return tuple(row[k] for k in ("title", "artist", "album", "durationMs"))

        songs, counts = scan()
        self.assertEqual(set(map(identity, songs)), {proper, original})
        self.assertEqual(counts["legacy WAV aliases"], 1)
        self.assertEqual(counts["ready for phone validation"], 1)
        self.assertEqual([s["lrc"] for s in songs], [CUES] * 2)
        # A different recording, different artist or duration cannot be supplied.
        for wrong in [original[:3] + (4999,), (original[0], "Other", *original[2:])]:
            rows, _ = scan(wrong)
            self.assertEqual(list(map(identity, rows)), [proper])
        for limit, value in [("MAX_SONGS", 1), ("MAX_SIZE", len(tool.encode(songs[:1])))]:
            with patch.object(tool, limit, value):
                rows, counts = scan()
                self.assertEqual(list(map(identity, rows)), [proper])
                self.assertEqual(counts["legacy aliases outside import limits"], 1)
        # A conflicting header remains a conflict on the original spelling.
        lrc.write_text("[ti:合図]\n" + CUES, encoding="utf8")
        self.assertEqual(list(map(identity, scan()[0])), [proper])

    def test_legacy_alias_never_replaces_an_existing_or_unusable_entry(self):
        good = ("合図", "歌手", "公演", 5000)
        raw = tuple(v.encode("gb18030").decode("latin1") for v in good[:3]) + (5000,)
        for name in ("合図", "Other"):
            (self.root / (name + ".wav")).touch()
            (self.root / (name + ".lrc")).write_bytes(CUES.encode("utf8"))

        def metadata(file):
            return (good, raw) if file.stem == "合図" else (raw, raw)

        with patch.object(tool, "metadata_pair", side_effect=metadata):
            songs, counts = tool.collect(self.root)
        self.assertEqual(counts["legacy WAV aliases"], 0)
        self.assertEqual(counts["filename and title disagree"], 1)
        self.assertEqual([s["title"] for s in songs], ["合図"])

    def test_utf16_stamps_and_metadata(self):
        for encoding in ("utf-16", "utf-8-sig", "utf-8"):
            value = "[ti:Recording]\n[ar:Artist]\n[al:Album]\n[00:01.00][00:03.000]例子"
            self.assertEqual(tool.check_text(value.encode(encoding), SONG), (value, 2))
        for invalid in ["[al:Other]\n" + CUES, "[00:06]Outside", "[00:60]Invalid",
                        "[offset:-2000]\n" + CUES, "[00:02]\0", "[00:00]\n[00:05]",
                        "[ti:Unknown]\n" + CUES, "x" * (tool.MAX_LRC + 1), "[00:00]x\n" * 601]:
            self.assertIsNone(tool.check_text(invalid.encode("utf-8"), SONG))
        self.assertIsNone(tool.check_text(b"\xff\xfe\xff", SONG))

    def test_check_text_requires_a_document_that_will_stay_timed_on_the_phone(self):
        for text in ("[offset:2000]\n" + CUES, "[producer:Person]\n" + CUES, "[offset:none]\n" + CUES,
                     "[offset:+1000]\n[00:00]Word\n[00:01]\n" + CUES,
                     "[offset:0]\n[offset:100]\n" + CUES,
                     "[00:00]<00:00.123>", "[00:01]one<00:08.000>two\n" + CUES,
                     CUES.replace("00:", "００:")):
            with self.subTest(item=text[:20]):
                self.assertIsNone(tool.check_text(text.encode(), SONG))
        # An opening instrumental rest can collapse into the first visible line.
        text = "[offset:1000]\n[00:00]\n[00:01]Beginning\n[00:04]End"
        self.assertEqual(tool.check_text(text.encode(), SONG), (text, 2))

    def test_later_change_to_an_earlier_source_aborts_even_if_times_are_preserved(self):
        first = self.root / "01. Recording.lrc"
        self.pair()
        self.pair("02. Recording")
        before = first.stat()

        def edit(path):
            if path.name.startswith("02."):
                first.write_bytes(CUES.replace("Test", "Edit").encode("utf8"))
                tool.os.utime(first, ns=(before.st_atime_ns, before.st_mtime_ns))
            return "Recording", "Artist", path.stem, 5000

        with self.assertRaisesRegex(ValueError, "changed"):
            tool.collect(self.root, edit)

    def test_current_recording_change_cancels_the_whole_scan(self):
        self.pair()

        def edit(path):
            path.write_bytes(b"Retagged")
            return SONG

        with self.assertRaisesRegex(ValueError, "changed"):
            tool.collect(self.root, edit)

    def test_new_sibling_during_scan_cannot_leave_an_ambiguous_match(self):
        self.pair()

        def edit(_):
            (self.root / "01. Recording.wav").touch()
            return SONG

        with self.assertRaisesRegex(ValueError, "changed"):
            tool.collect(self.root, edit)

    def test_recheck_rejects_a_changed_earlier_recording(self):
        self.pair()
        self.pair("02. Recording")

        def edit(path):
            if path.name.startswith("02."):
                (self.root / "01. Recording.flac").write_bytes(b"changed")
            return "Recording", "Artist", path.stem, 5000

        with self.assertRaisesRegex(ValueError, "changed"):
            tool.collect(self.root, edit)

    def test_short_files_stay_excluded_unless_each_file_was_reviewed(self):
        self.pair("01. Recording", "[00:01]Intro")
        self.pair("02. Recording", "[00:01]End")
        self.pair("03. Recording", CUES)
        def tags(path):
            return "Recording", "Artist", path.stem, 5000
        self.assertEqual(len(tool.collect(self.root, tags)[0]), 1)
        selected = self.root / "01. Recording.lrc"
        token = tool.review_token(selected)
        songs, counts = tool.collect(self.root, tags, reviewed=[token])
        self.assertEqual([s["lrc"] for s in songs], ["[00:01]Intro", CUES])
        self.assertEqual(counts["reviewed short files"], 1)
        self.assertEqual(counts["short files requiring review"], 1)
        selected.write_text("[00:01]Wrong", encoding="utf8")
        with self.assertRaisesRegex(ValueError, "review"):
            tool.collect(self.root, tags, reviewed=[token])

    def test_repeated_line_needs_review_even_with_many_distinct_cues(self):
        multi = "".join(f"[00:0{i}.00]" for i in range(5))
        cases = [multi + "Same", "\n".join(f"[00:0{i}.00]Same" for i in range(5)),
                 "[ti:Recording]\n[ar:Artist]\n[00:00.0]  SAME  \n" + multi + "Same",
                 multi + "  Test   line\n[00:01.50]test line",
                 "[00:00]<00:00.00>Same\n" + multi + "<00:01.00>Same"]
        for case in cases:
            with self.subTest(case=case):
                self.pair(text=case)
                songs, counts = self.scan()
                self.assertEqual((songs, counts["repeated text requiring review"]), ([], 1))
                token = tool.review_token(self.root / "01. Recording.lrc")
                songs, counts = tool.collect(self.root, lambda _: SONG, reviewed=[token])
                self.assertEqual((counts["reviewed repeated files"], len(songs)), (1, 1))
                self.assertEqual(songs[0]["lrc"], case)
                self.pair(text=case.replace("Same", "Revised").replace("line", "word"))
                with self.assertRaisesRegex(ValueError, "review"):
                    tool.collect(self.root, lambda _: SONG, reviewed=[token])

    def test_repeating_chorus_is_allowed_alongside_a_different_line(self):
        self.pair(text="[00:00][00:01][00:02][00:03]Refrain\n[00:04]Verse")
        self.assertEqual(len(self.scan()[0]), 1)
        self.pair(text="[00:00][00:01][00:02][00:03]Same")
        parts = self.scan()[1]
        self.assertEqual((parts["short files requiring review"], parts["repeated text requiring review"]), (1, 0))

    def test_review_cannot_override_version_and_content_rejections(self):
        for body in ["[ar:Other]\\n[00:02]Test", "[00:14]Past the end", "Not timed"]:
            self.pair(text=body)
            token = tool.review_token(self.root / "01. Recording.lrc")
            with self.assertRaisesRegex(ValueError, "review"):
                tool.collect(self.root, lambda _: SONG, reviewed=[token])
        self.pair(text="[00:01]Verse")
        token = tool.review_token(self.root / "01. Recording.lrc")
        self.pair("02. Recording", "[00:01]Verse")
        with self.assertRaisesRegex(ValueError, "review"):
            tool.collect(self.root, lambda _: SONG, reviewed=[token])
        with self.assertRaisesRegex(ValueError, "review"):
            tool.collect(self.root, lambda _: SONG, reviewed=["not-a-token"])

    def test_tag_requires_one_value_and_bounded_nonempty_text(self):
        for tag in ["one", ["a", "b"], [" "], ["a\n"], ["a" * 513]]:
            with self.assertRaises(ValueError):
                tool.tag({"title": tag}, "title", "TIT2")
        self.assertEqual(tool.tag({"TIT2": ["Artist"]}, "title", "TIT2"), "Artist")

    def test_limits(self):
        for rows in [[], [{}] * (tool.MAX_SONGS + 1), [{"lrc": "x" * tool.MAX_SIZE}]]:
            with self.assertRaises(ValueError):
                tool.encode(rows)

    def test_large_personal_collection_keeps_every_entry_within_the_byte_limit(self):
        rows = [dict(title=f"Recording {i}", artist="Artist", album="Album", durationMs=5000, lrc=CUES)
                for i in range(4096)]
        for count in (2081, 4096):
            data = tool.encode(rows[:count])
            self.assertEqual(json.loads(data)["songs"], rows[:count])
        with self.assertRaisesRegex(ValueError, '4096'):
            tool.encode(rows + rows[:1])
        with self.assertRaisesRegex(ValueError, '8 MiB'):
            tool.encode([dict(row, lrc=CUES * 60) for row in rows])


if __name__ == "__main__":
    unittest.main()
