"""Owner-supplied LRC only. No audio, streaming service, USB or download."""
import contextlib
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import prepare_offline_lyrics as tool

META = "[ti:Sample]\n[ar:Artist]\n[al:Album]\n[length:04:13.031]\n"
MARKS = "\n".join(f"[00:0{i}.00]Marker {i}" for i in range(5))


class StandaloneLrc(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)

    def write(self, name="01. Sample.lrc", body=META + MARKS, encoding="utf8"):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(body.encode(encoding))
        return path

    def scan(self, **kwargs):
        return tool.standalone(self.root, **kwargs)

    def test_explicit_lyrics_folder_without_a_recording_uses_full_headers_unchanged(self):
        for encoding in ("utf8", "utf-8-sig", "utf-16"):
            with self.subTest(encoding=encoding):
                self.write(encoding=encoding)
                with patch.object(tool, "metadata_pair", side_effect=AssertionError):
                    songs, counts = self.scan()
                self.assertEqual(songs, [dict(title="Sample", artist="Artist", album="Album",
                                              durationMs=253031, lrc=META + MARKS)])
                self.assertEqual(counts["ready for phone validation"], 1)
                self.assertNotIn(self.root.name, tool.encode(songs).decode())
                self.assertEqual(tool.collect(self.root)[0], [])

    def test_filename_credits_and_exact_milliseconds_including_zeroes(self):
        header = "[title:題名]\n[Artist:歌手]\n[ALBUM:公演]\n[length:70:01.000]\n"
        self.write("01-02-題名.lrc", header + MARKS)
        self.assertEqual(self.scan()[0][0]["durationMs"], 4201000)
        self.write("02. Sample.lrc", META.replace("04:13.031", "00:04.000") + MARKS)
        self.assertEqual(len(self.scan()[0]), 2)

    def test_duration_never_comes_from_the_last_cue_or_a_rounded_time(self):
        for clock in ("", "-1", "4:13", "4:13.03", "4:13.0301", "04:13:031", "4:60.010",
                      "00:03.999", "00:00.000", "04:13.031 ]\n[length:04:13.031"):
            with self.subTest(clock=clock):
                self.write(body=META.replace("04:13.031", clock) + MARKS)
                self.assertEqual(self.scan()[0], [])

    def test_invalid_identity_or_timed_text_always_refused(self):
        for header in META.splitlines():
            self.write(body=META.replace(header, "") + MARKS)
            self.assertEqual(self.scan()[0], [])
        for bad in [META.replace("Album", ""), META.replace("Sample", "Sample (Live)"),
                    META.replace("Artist", "Guest\tArtist"), META.replace("Artist", "a" * 513),
                    "[title:Other]\n" + META, "[artist:Artist]\n" + META,
                    META + "[ar:New]\n", META + "[al:Other]\n", META + "[offset:foo]\n",
                    META + "[garbage:12]\n", META + "[offset:1]\n[offset:0]\n"]:
            with self.subTest(header=bad):
                self.write(body=bad + MARKS)
                self.assertEqual(self.scan()[0], [])
        for body in ("Untimed", "[04:13.032]Too late", "x" * 65536, "[00:01]Text\nUntimed",
                     "[00:01]<00:01.00>word<05:00.000>end\n" + MARKS,
                     "[offset:3000]\n" + MARKS, MARKS + "\n[ti:Sample]"):
            self.write(body=META + body)
            self.assertEqual(self.scan()[0], [])

    def test_numeric_markers_must_use_the_same_ascii_grammar_as_the_phone(self):
        for text in (META.replace("04:", "０４:") + MARKS, META + MARKS.replace("[00:", "[００:"),
                     META + "[offset:１]\n" + MARKS, META + MARKS.replace("\n", "\u2028")):
            with self.subTest(separators=text.count("\n")):
                self.write(body=text)
                self.assertEqual(self.scan()[0], [])

    def test_word_only_rest_markers_do_not_count_towards_five_visible_times(self):
        rests = "".join(f"[00:0{j}]<00:0{j}.00>\n" for j in range(4))
        self.write(body=META + rests + "[00:04]Start\n[00:05]End")
        songs, counts = self.scan()
        self.assertEqual((songs, counts["short files requiring review"]), ([], 1))

    def test_overlong_repetition_or_grouped_translation_is_rejected(self):
        for text in ("[00:01]" * 601 + "End", MARKS + "\n[00:03]" + "A" * 420 + "\n[00:03]" + "B" * 412):
            with self.subTest(length=len(text)):
                self.write(body=META + text)
                self.assertEqual(self.scan()[0], [])

    def test_valid_enhanced_word_timing_lists_rests_and_extra_languages(self):
        self.write(body=META + "[by:Person]\n" + MARKS + "\n[00:03]<00:03.000>予<00:03.350>告\n[00:05]")
        self.assertEqual(len(self.scan()[0]), 1)
        self.write(body=META + MARKS.replace("[", "<").replace("]", ">"))
        self.assertEqual(len(self.scan()[0]), 1)

    def test_ambiguous_copies_excluded_even_if_one_has_bad_cues(self):
        self.write()
        self.write("02. Sample.lrc", META + "[04:19]Invalid")
        self.write("03. Sample.lrc", META.replace("Album", "Other") + MARKS)
        songs, counts = self.scan()
        self.assertEqual([s["album"] for s in songs], ["Other"])
        self.assertEqual(counts["duplicate recording"], 2)

    def test_nonrecursive_hidden_or_adjacent_audio_and_ambiguous_siblings_excluded(self):
        self.write("Album/01. Sample.lrc")
        self.write(".Sample.lrc")
        self.write()
        self.write("01. Sample.FLAC", "Unreadable")
        self.assertEqual(self.scan()[0], [])
        self.assertEqual(self.scan()[1]["missing or ambiguous sibling"], 1)

    def test_review_stays_bound_to_each_standalone_file_and_its_contents(self):
        p = self.write(body=META + "[00:01]Short")
        token = tool.review_token(p)
        self.assertEqual(self.scan()[0], [])
        self.assertEqual(len(self.scan(reviewed=[token])[0]), 1)
        self.write(body=META + "[00:00][00:01][00:02][00:03][00:04]One line")
        with self.assertRaisesRegex(ValueError, "review"):
            self.scan(reviewed=[token])
        self.assertEqual(self.scan()[1]["repeated text requiring review"], 1)
        self.assertEqual(len(self.scan(reviewed=[tool.review_token(p)])[0]), 1)
        self.write(body=META.replace("Album", "") + MARKS)
        with self.assertRaisesRegex(ValueError, "review"):
            self.scan(reviewed=[tool.review_token(p)])

    def test_recheck_rejects_new_duplicate_changed_contents_and_late_audio(self):
        path = self.write()
        original = tool.check_text
        for change in ("copy", "audio", "same-size"):
            with self.subTest(change=change):
                self.write()

                def edit(data, recording):
                    if change == "copy":
                        self.write("02. Sample.lrc")
                    elif change == "audio":
                        self.write("01. Sample.wav")
                    else:
                        self.write(body=META + MARKS.replace("Marker", "Edited"))
                    return original(data, recording)

                with patch.object(tool, "check_text", side_effect=edit):
                    with self.assertRaisesRegex(ValueError, "changed"):
                        self.scan()
                for f in self.root.iterdir():
                    if f != path:
                        f.unlink()

    def test_command_is_local_only_dry_by_default_and_writes_one_new_private_file(self):
        self.write()
        script = Path(tool.__file__).resolve()
        command = [sys.executable, "-X", "utf8", "-S", str(script), "--lyric-folder", str(self.root)]
        result = subprocess.run(command, capture_output=True, check=True)
        self.assertIn(b"Dry run", result.stdout)
        self.assertNotIn(b"Sample", result.stdout)
        self.assertEqual(len(list(self.root.iterdir())), 1)
        for args in (["--music", str(self.root)], ["--concert-boundaries"], ["--player-transport", "7"]):
            with self.subTest(args=args):
                rejected = subprocess.run(command + args, capture_output=True)
                self.assertNotEqual(rejected.returncode, 0)
                self.assertNotIn(b"Sample", rejected.stderr)
        dest = self.root / "out.dx340-lyrics.json"
        output = command + ["--out", str(dest)]
        subprocess.run(output, capture_output=True, check=True)
        encoded = dest.read_bytes()
        self.assertEqual(json.loads(encoded)["songs"], self.scan()[0])
        result = subprocess.run(output, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(dest.read_bytes(), encoded)

    def test_player_mode_rejected_before_creating_any_usb_endpoint(self):
        self.write()
        with patch.object(sys, "argv", ["prepare", "--lyric-folder", str(self.root), "--player-transport", "7"]), \
                patch("player_flac_editions.UsbMusic", side_effect=AssertionError), \
                contextlib.redirect_stderr(io.StringIO()) as err:
            with self.assertRaises(SystemExit):
                tool.main()
        self.assertIn("--music", err.getvalue())


if __name__ == "__main__":
    unittest.main()
