# Personal lyric files copied to the DX340

**28 December 2026 · 16:06 HKT.** The owner authorized the [600 matched destinations](2026-12-27-offline-media.md#matching-additional-recordings-28-december-hkt) in the player's internal Music folder. This supersedes the earlier instruction to wait for a destination. [Redacted counts](2026-12-28-lyric-transfer.json) exclude all personal paths, lyric text and file digests.

## File transfer verified

The recording checks covered 3,066 WAV and FLAC tracks. The approved set comprised 552 direct matches, 24 with differing player labels and 24 concert cuts checked against the corresponding audio. One PC file was used twice, giving 599 distinct PC paths and 600 destinations across 35 existing folders.

The preflight checked recording identities, canonical parents, the destination names including equivalent spellings and the original files' hashes. ADB created only previously absent files beside their recordings using shell no-clobber mode. Each of the 24 batches contained 25 files. The final inventory and SHA-256 readback confirmed the following.

| Check | Result |
| --- | --- |
| New timed lyric files identical to their PC copies | 600 of 600, totaling 1,772,920 bytes |
| Existing lyric files with unchanged checksums | 1,481 of 1,481 |
| Lyric files after the transfer | 2,081 |
| Files counted in Music, excluding system bookkeeping | 4,585 before and 5,185 after |
| Existing paths removed or overwritten | 0 |

The other 985 recordings had no verified addition in this pass. Leave the 33 review candidates and the 952 without confirmed matches alone. Keep the original recordings, concert backups, pairings, controller approval, storage, volume and Apple Music SD Card downloads unchanged. The private manifest, receipt and searchable report stay outside Git.

## Pixel and DX340 observations

The Pixel 9a ran Android 17 and Remote 0.2.0 release 25 (`49b0ce76`). The iBasso DX340 ran Android 13, Companion 0.1.0 debug 1 (`279819a8`), Mango 4.1.37 (240) and Apple Music 7.1.0 (1635). No app was reinstalled. The player remained asleep through the transfer and recorded checks. Bluetooth carried remote requests. USB powered the setup and provided diagnostics. Network radios were enabled, so this run cannot establish strict network isolation. No online lyric search or Apple Music screen read was used.

| Physical check | Observed result |
| --- | --- |
| Mango Music folders | The Pixel showed the expected lyric indicator and cover for 21 and 25 new entries in two folders. The nine other tracks without files showed no false indicators. Eight captures covered all 55 rows. |
| Mango reader | The existing timed file for the paused Mango recording showed four matching lines before and after a Remote restart. The paused reading stayed at 0:46 of 0:59, marked last reported. |
| Apple Music reader | The paused single retained its cover across a Remote restart. Both attempts reported no matching offline lyrics. The 600 additions do not include this single. A longer concert take is a different recording. |
| Queue artwork | Covers were present on all 35 Mango and 73 Apple Music rows checked. This covers the current queues only. |

Both sources stayed paused. No playback, moving highlights, audio or whole Apple Music library coverage was verified by this run. The owner needed to unplug the DX340, so the additional folder inspection stopped after two folders. The transfer and checksum checks had already finished.

## Windows replay and next check

The Kotlin and Dart checks read all 600 additions as timed lyrics and reopened 600 saved copies. Using the recorded local audio metadata, each source lookup matched 599 of 600 new rows and retained its earlier results on all 1,481 prior rows. No wrong matches were observed in that replay. One recording needs review because the folder and artist differ and the filename includes the artist. Preserve the file and use an explicit local choice if needed. These are PC results.

On reconnection, inspect actual builds, playback state, display and inventory before continuing. Preserve the 2,081 files. Do not repeat the transfer. Check the remaining 554 new rows across 33 folders, then verify the reader on a newly added track and on an exact Apple Music recording where available. Keep the DX340 asleep and avoid automatic Apple Music screen reads. Record network isolation, any playback and physical Apple device tests separately.
