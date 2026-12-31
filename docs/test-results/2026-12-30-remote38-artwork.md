# Remote 38 artwork recovery on Android and iPhone

30 December 2026 · Windows · Hong Kong time. Follow-up to the [Remote 37 Pixel scan](2026-12-30-remote37-offline.md). Remote 38 is a local candidate. **All physical artwork results below are from Remote 37.** The separate [installation certificate check](2026-12-30-physical-installation-certificates.md) controls the current device baseline.

## Findings on the Pixel with Remote 37

The cold visit showed 108/108 playlist pictures. Song pictures inside the lists had separate failures. Playlist 5 still had the same 11 blanks at 17–19, 29–32 and 43–46. The measured page widths left just one shared row at two boundaries. The earlier simulation used two shared rows. Playlist 31 lost its live controls on a nine-row final scroll. Four of the final labels had appeared before, though the final sequence as a whole was distinct.

The saved Pixel captures also show why inferring artwork from a displayed title and artist would be unsafe. Rows 36–37 in playlist 5 had identical displayed labels and different pictured tiles. Their sampled RGB correlation was −0.45 and their mean absolute channel difference was 81.6 on a 0–255 scale. This measures what the Pixel displayed. It does not identify the correct cover for either recording.

The last artwork observation at 20:59 was 3,728 previews, up from 3,219. The full scan had paused at playlist 31. It counted 7,985 rows including 84 provisional rows in that playlist. Of 711 gaps, 685 were in completed lists and 26 were provisional. The separate installation test began later. The [21:33 status entry](../status.md) records the certificate-enabled Remote 37 (`1520c5fc64fa…`), Companion (`69357cc72152…`), the same 3,728 saved previews and Resume at playlist 31. Check the latest record before accessing devices.

## Changes in the shared Flutter app

- **One playlist at a time.** In a verified Apple Music playlist, choose **Sync playlist artwork → Sync playlist**. Both Android and iPhone use the same confirmation, progress, Stop and result logic. It can wake the player. The action reopens only the matching folder through live controls, without pressing a song or advancing the full scan. A missing permission, stale selection, expired session, unnumbered folder or album cannot authorize it. Stop and a failed read keep the full scan's saved position. See the [guide](../connection-guide.md#recheck-one-apple-music-playlist).
- **Repeated titles.** A three-, five- or seven-song sequence can identify a particular occurrence. An uncertain overlap stays provisional until fresh views on the return trip independently span every disputed boundary and reach the same numbered opening. The phone checks the player, source session, folder, available controls, ordered rows and image bytes. An interrupted return or changed order cannot publish the provisional links. Consecutive copies can share artwork only when the player shows the same picture for both with enough surrounding context.
- **Restoring earlier images.** Initially only repaired gaps survived some repeated boundaries. Now the phone also holds the hashes of eligible forward pictures until the return confirms the order. A conflicting return image disqualifies that match. A unique final song with no following neighbour needs its own live picture and the complete order. No extra page request is made just to populate these links. The gap count now recognizes an independently restored numbered opening row when its actual saved picture and original position agree.
- **Final page.** A shortened last scroll can be recognized despite individual repeats elsewhere. Its order must match both the preceding screen and the accumulated list, with unique ends, distinct rows and fresh controls. A display association never supplies a tap, playback target or lyric request. The phone uses the Companion’s existing Bluetooth browse responses and saved previews. It does not extract private Apple Music downloads.

## Local checks

The integrated Android candidate includes the installation certificate changes and bond refresh correction. It was built from a separate copy of 245 inputs in `work/dec30-fresh/r38-final`. All source inputs were compared to the checkout. Flutter 3.41.4, Dart and the Android toolchain ran locally.

| Check | Observed result |
| --- | --- |
| `flutter pub get --offline --enforce-lockfile`, `flutter analyze --no-pub` | Lockfile accepted. No analyzer issues. |
| `flutter test --no-pub --reporter expanded --concurrency 3 --timeout 5m` | 2,747 tests passed in 6 min 1 s. |
| `gradlew.bat --offline --no-daemon --max-workers=2 :core-protocol:test :controller-core:testDebugUnitTest` | 196 protocol and 31 controller tests passed, zero skipped. |
| `flutter build apk --release --no-pub` | Android Remote 0.2.0 (38) built. Original signing identity, package, launcher, features and permissions matched the saved certificate-enabled Remote 37 readback. |
| Format and patch | Seven edited Dart files unchanged by the formatter. `git diff --check` passed. |
| GitHub Actions and hardware | Not run for this candidate. Flutter iPhone widget cases do not verify a signed iPhone build, real Bluetooth or Watch behavior. |

Local candidate `artifacts/dec30-fresh/Remote-38-final.apk` has SHA-256 `9e5dd0971cc4c7b9d00ad64ce056598254f3cbb6d96314525275ccf715c01dad`. The earlier isolated artwork build and first combined build are superseded. Do not install an artwork-only APK on a certificate-enabled pair. Keep APKs, signing material, source indexes, screenshots, titles and private diagnostics outside Git.

## Additional simulations

All 26 additional replays passed. The source for these extra local runs was the same frozen Flutter code. Each playlist model uses the measured label repetition and gaps, synthetic row IDs and distinct test pictures by occurrence. Some page widths were interpolated, and reverse windows and image availability were simulated. The phone first sees pictures at the previously visible positions. In the case shown here it receives pictures on the return windows, then restarts and receives **no new pictures**. The methods check every displayed test picture against its intended row. These results are conditional on the replies, and cannot predict which JPEGs a real player will send.

| Playlist model | Previously blank rows filled | Pictured after synthetic restart | Blanks after restart | Wrong picture |
| --- | ---: | ---: | ---: | ---: |
| 2 | 249/265 | 968/991 | 23 | 0 |
| 3 | 0/3 | 66/70 | 4 | 0 |
| 5 | 11/11 | 56/58 | 2 | 0 |
| 31 | 21/26 | 79/84 | 5 | 0 |

The new matches and cold totals differ because some previously visible pictures have no unambiguous saved match when the simulated player supplies no new pictures. In playlist 5 these are rows 36–37. Playlist 3 has adjacent copies at 29–30 and 55–56. Supplying different pictures on those copies must not produce a shared match. With no return pictures and no Songs inventory the single-playlist tests added zero missing pictures. Separate replay of the earlier 4,328-row Songs geometry and a 116-track playlist restored 115 exact pictures and left one blank. The physical Remote 37 visit had 4,329 Songs rows.

**Failures kept separate.** The original short-tail test rejected the first implementation because a copy of the opening song could be mistaken for an interior match. The code now rejects that case. Three no-image restart cases lost row 20 before the forward-link fix. A repeated numbered opening test counted one extra gap before the counter fix. All 14 focused single-boundary cases passed after the changes, including Stop before confirmation, conflicting images, missing numbers, changed tail and reused controls. A scratch fixture also incorrectly reused the opening row keys for unrelated labels. Its initial mismatches were discarded and the test corrected to use consistent identities and an empty initial detail image set.

## Next physical check

1. Review the [separate certificate work](2026-12-30-physical-installation-certificates.md) and confirm both devices are available. Recheck the live build, signer, saved previews, controller access, approval and network state. Never replace the Companion just to test phone artwork. Get the owner's authorization for a new installation and scan.
2. For a targeted check, use the single-playlist action on 5 and 31, confirm the result and verify that the full scan is still paused at 31. Compare every row after an offline Remote restart. Keep the previously pictured rows, newly recovered rows and remaining gaps separate. Do not press a track, change volume, search for lyrics or clear pictures.
3. A full **Resume** is a separate choice. It rechecks the unfinished list and continues to the remaining playlists, Albums and Artists. It can take hours. Restore the original network settings after any authorized offline check. Repeat on the same library from a personally signed iPhone build on Mac. Keep actual devices, local simulations and hosted workflows separate.
