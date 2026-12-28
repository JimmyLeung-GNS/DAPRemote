"""Synthetic PCM, tags and marker lines. No device or music is needed."""
import hashlib
from pathlib import Path, PurePosixPath
import tempfile
import unittest
import wave

import prepare_offline_lyrics as tool
from test_player_flac_editions import DOCUMENT, FRAMES, Player, fixture

COUNT = "verified concert boundary aliases"
HERE = PurePosixPath("Artist/Live/02. Sample.flac")
EVENT = " (Artist LIVE「Concert」)"
# Distinct, repeatable bytes make a one-frame shift detectable.
DATA = bytes(range(253))
PCM = (DATA * (FRAMES * 4 // len(DATA) + 1))[:FRAMES * 4]
BEFORE = bytes([254]) * len(PCM)
AFTER = bytes([255]) * len(PCM)


def player_clip(offset=0, extra=3, *, data=None, title="Sample", album="Concert", **kwargs):
    start = len(BEFORE) + offset * 4
    end = start + (FRAMES + extra) * 4
    samples = (BEFORE + PCM + AFTER)[start:end] if data is None else data
    return fixture(title=title, album=album, frames=FRAMES + extra,
                   digest=hashlib.md5(samples, usedforsecurity=False).digest(), **kwargs)


class ConcertEditions(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.folder = self.root / "Artist" / "Album"
        self.folder.mkdir(parents=True)
        self.tags = {}
        self.before = self.record("1-01-", "Intro" + EVENT, BEFORE)
        self.sample = self.record("1-02-", "Sample" + EVENT, PCM, DOCUMENT)
        self.after = self.record("1-03-", "Outro" + EVENT, AFTER)

    def record(self, number, title, data, text="[00:00.00]Short"):
        path = self.folder / (number + title + ".wav")
        with wave.open(str(path), "wb") as stream:
            stream.setparams((2, 2, 8000, 0, "NONE", "NONE"))
            stream.writeframes(data)
        path.with_suffix(".lrc").write_text(text, encoding="utf8")
        self.tags[path] = (title, "Artist", "Set", 5000)
        return path

    def collect(self, data, path=HERE, **kwargs):
        player = data if isinstance(data, Player) else Player({path: data})
        return tool.collect(self.root, self.tags.__getitem__, player=player, concert_boundaries=True, **kwargs)

    def test_opt_in_requires_usb_and_keeps_the_default_strict(self):
        with self.assertRaisesRegex(ValueError, "player-transport"):
            tool.collect(self.root, self.tags.__getitem__, concert_boundaries=True)
        for source in [player_clip(), player_clip(8, -8)]:
            rows, counts = tool.collect(self.root, self.tags.__getitem__, player=Player({HERE: source}))
            self.assertEqual(len(rows), 1)
            self.assertEqual(counts[COUNT], 0)

    def test_first_and_last_samples_including_both_adjacent_files(self):
        for offset, extra, duration in [(0, 3, 5000), (0, -3, 5000), (8, 3, 5000),
                                        (-16, 14, 5002), (-8, 11, 5001), (8, -11, 4999)]:
            with self.subTest(offset=offset, extra=extra):
                rows, counts = self.collect(player_clip(offset, extra))
                self.assertEqual(counts[COUNT], 1)
                self.assertEqual(counts["short files requiring review"], 2)
                self.assertEqual(len(rows), 2)
                self.assertEqual(rows[1], dict(title="Sample", artist="Artist", album="Concert",
                                               durationMs=duration, lrc=rows[0]["lrc"]))

    def test_exact_copy_is_counted_only_once_and_needs_no_boundary_option(self):
        rows, counts = self.collect(player_clip(0, 0))
        self.assertEqual((len(rows), counts["verified player FLAC aliases"], counts[COUNT]), (2, 1, 0))

    def test_wrong_sample_anywhere_fails_even_if_all_labels_and_clocks_match(self):
        raw = PCM + AFTER[:12]
        for i in [0, len(PCM) // 2, len(PCM) - 1, len(raw) - 1]:
            wrong = raw[:i] + bytes([raw[i] ^ 1]) + raw[i + 1:]
            self.assertEqual(len(self.collect(player_clip(data=wrong))[0]), 1)

    def test_both_edges_and_length_bounded_half_ms_and_partial_start_refused(self):
        for offset, extra in [(-24, 10), (24, -10), (16, 1), (-16, -1), (0, -17),
                              (0, 4), (0, -12), (3, 0), (-16, 17)]:
            with self.subTest(offset=offset, extra=extra):
                self.assertEqual(len(self.collect(player_clip(offset, extra))[0]), 1)

    def test_player_credits_format_track_name_and_concert_must_agree(self):
        for kw in [dict(bits=24), dict(artist="Guest"), dict(title="Wrong"),
                   dict(album="Another concert"), dict(other=["TITLE=Sample"])]:
            self.assertEqual(len(self.collect(player_clip(**kw))[0]), 1)
        for name in ["02. Other.flac", "02. Sample 2.flac"]:
            self.assertEqual(len(self.collect(player_clip(), HERE.with_name(name))[0]), 1)
        self.assertEqual(len(self.collect(player_clip(title="Sample" + EVENT),
                                          HERE.with_name("Sample" + EVENT + ".flac"))[0]), 1)

    def test_numbered_neighbor_must_be_known_unambiguous_and_same_album(self):
        other = self.record("1-03-", "Wrong" + EVENT, AFTER)
        self.assertEqual(len(self.collect(player_clip())[0]), 1)
        other.with_suffix(".lrc").unlink()
        self.assertEqual(len(self.collect(player_clip())[0]), 1)
        other.unlink()
        self.assertEqual(len(self.collect(player_clip())[0]), 2)
        self.tags[self.after] = (self.tags[self.after][0], "Artist", "Another", 5000)
        self.assertEqual(len(self.collect(player_clip())[0]), 1)
        self.after.with_suffix(".lrc").unlink()
        self.assertEqual(len(self.collect(player_clip())[0]), 1)
        self.before.with_suffix(".lrc").unlink()
        self.assertEqual(len(self.collect(player_clip(-16, 14))[0]), 1)

    def test_changed_directory_or_file_during_second_pass_aborts(self):
        def extra_copy(player):
            if player.lists == 2:
                self.record("1-03-", "Another" + EVENT, AFTER)

        with self.assertRaisesRegex(ValueError, "changed"):
            self.collect(Player({HERE: player_clip()}, on_list=extra_copy))

    def test_other_disc_cannot_supply_next_samples(self):
        self.after.unlink()
        self.record("2-03-", "Other" + EVENT, AFTER)
        self.assertEqual(len(self.collect(player_clip())[0]), 1)

    def test_repeated_local_source_or_player_recording_is_ambiguous(self):
        for second in [player_clip(), player_clip(title="Other"), player_clip(data=PCM + bytes(12))]:
            self.assertEqual(len(self.collect(Player({HERE: player_clip(),
                                                     HERE.with_name("Other.flac"): second}))[0]), 1)
        self.record("1-04-", "Sample (Artist LIVE「Concert」Hall)", PCM, DOCUMENT)
        self.assertEqual(len(self.collect(player_clip())[0]), 2)

    def test_plain_title_or_duration_never_enables_shifted_copy(self):
        self.record("1-04-", "Plain", PCM, DOCUMENT)
        rows, counts = self.collect(player_clip(0, -2, title="Plain"), HERE.with_name("Plain.flac"))
        self.assertEqual((len(rows), counts[COUNT]), (2, 0))

    def test_double_session_caption_needs_identical_album_and_artist_confirmation(self):
        title = "Ballad -Session-"
        path = HERE.with_name("02. Ballad (Session).flac")
        local = self.record("02-", title, PCM, DOCUMENT)
        data = player_clip(0, -2, title="Ballad (Session)", album="Session")
        for label in ["Set", "Guest - Session", "Artist - Session 2", "Artist - Session (Mix)"]:
            self.tags[local] = (title, "Artist", label, 5000)
            self.assertEqual(self.collect(data, path)[1][COUNT], 0)
        for label in ["Artist - Session", "Artist - Session (Blu-ray Rip)"]:
            self.tags[local] = (title, "Artist", label, 5000)
            self.assertEqual(self.collect(data, path)[1][COUNT], 1)

    def test_lyric_header_and_review_gate_are_still_required(self):
        private = self.sample.with_suffix(".lrc")
        private.write_text("[ti:Sample" + EVENT + "]\n" + DOCUMENT, encoding="utf8")
        rows, counts = self.collect(player_clip())
        self.assertEqual((len(rows), counts["player aliases with conflicting tags"]), (1, 1))
        private.write_text("[00:01.00]Intro", encoding="utf8")
        self.assertEqual(self.collect(player_clip())[0], [])
        rows, counts = self.collect(player_clip(), reviewed=[tool.review_token(private)])
        self.assertEqual((len(rows), counts[COUNT]), (2, 1))


if __name__ == "__main__":
    unittest.main()
