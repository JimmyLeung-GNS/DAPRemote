# Cover recovery and Apple Music lyrics

**28 December 2026 · 22:37 HKT · Windows handoff.** All three personal updates were installed in place. The Apple apps launched with their saved approvals and the DX340 restored its service. The owner was notified that the devices could be unplugged. Hands-on artwork and translation checks remain open.

The owner reported missing song and playlist images in both music apps after the [earlier 28 December device checks](2026-12-28-apple-devices.md). Those observations were on iPhone and LyricsLive 25, Watch and launcher 13 and Companion `279819a8`. The owner subsequently requested personal updates on all three devices, with hands-on music testing still stopped.

## Installed versions and preservation

| Device | Installed package | Physical evidence |
| --- | --- | --- |
| Recover.Me, iPhone 15 Pro, iOS 27.4 | DX340 Remote 0.2.0 (26) including LyricsLive 26 | The installed app changed from 25 to 26. The running executable belonged to the new installation. The saved player, name and automatic reconnect setting matched. The saved lyrics directory still contained one entry and the covers directory 120. The directory summaries matched after launch. This checks the inventory only. |
| Apple Watch Series 8, watchOS 26.6.1 | DX340 Remote 0.2.0 (14) including launcher 14 | The wireless connection failed during a lock check before the first install attempt. After the Watch woke, the installed app changed from 13 to 14. The new executable launched and the saved player, name and automatic reconnect setting matched. |
| iBasso DX340, Android 13 | Companion 0.1.0 (1), APK `1450b442df2b` | The package name and version code are unchanged. The APK read back from the player exactly matched the signed file. The service recovered after replacement. The approval digest, five approvals, eight Bluetooth bonds, preference hashes, five observed permission grants, notification listener, two accessibility services and mounted storage summary remained unchanged. |

Before and after the Companion update, Mango was paused at 25,583 ms and Apple Music at 67,254 ms with Apple Music selected. Active Bluetooth sessions dropped during replacement. The preservation checks establish saved access. Simultaneous control after this update still needs a real command check when testing resumes.

The update did not start playback, change volume, pair a device, grant permissions, navigate Apple Music, move downloads or change the music library. No online lyric search or store upload took place. The storage check did not revalidate the contents of the SD card or the concert backups. The Pixel was outside this update.

## Build and install evidence

The 46 changed source, protocol and test files were checked against an isolated build tree based on `da8307a45fd3ac024bcd65cd3bb237800bf23825`. The outgoing checkpoint adds documentation to those inputs. Generated packages, raw device records and signing material stay outside Git.

* **Apple.** Xcode 27.2 (27B52) built Release for generic iOS and watchOS using the Runner workspace and DXRemoteWatch project. The Flutter entry point was `lib/main.dart`. The Gamenoodlesoup Ltd profiles covered the two target devices. Both apps and both extensions passed identity, signer continuity, signature, version and architecture checks. The package receipts were checked again before `xcrun devicectl device install app`. Installed application queries and the executable paths after launch verified both parent apps. Extension versions are from the signed packages. The complications and Live Activity were not exercised on these builds.
* **Companion.** Offline Gradle 8.14 `:host-app:assembleDebug` preserved the development variant. All 295 build inputs matched before and after assembly. The package contained the new image and translation handling, with no Internet permission. The original signing certificate matched both the installed APK and the local transfer kit. The signed payload matched the compiled contents and passed signature and alignment checks before `adb -d install -r --no-incremental`. The previous APK had SHA-256 `279819a80571804e5a72608d5d8591804cdd9378e53ff5d8ed8dbf5113d86882`.
* **Build scope.** The optional local iPhone simulator build was withdrawn while queued. It did not run. The owner made a one-time scheduling exception for the three device builds. The results below are local. Check GitHub Actions for the exact outgoing commit separately.

| Local release executable or installed APK | SHA-256 |
| --- | --- |
| iPhone Runner | `bd5c0e9256af9946fcb11aebb6fc5ff36aef5f8bc21cb5c387495ad4e35fbe8b` |
| iPhone Flutter App framework | `aec7f737551e10bfeca8c65d03874f49502b0b62ad3cdc1e1534d679b4ba747d` |
| LyricsLive | `a1b497613962bc5b1f562ad2ec9aaed091ea2366a43a2392716f89f57bba9450` |
| DXRemoteWatch | `b65b6adaf52ccf602f8270254b8691afc12f127536f452c0b5d4c58187f85a8a` |
| DXWatchLauncher | `157b6c977d9a3d02ecbf5454892337a8418e1a798467162ddef9d5bb63731786` |
| Companion APK | `1450b442df2b7c1ff2fe0c97d93d99c287a0ebaf402e4cdd13c2ae9f51165f56` |

## Continue on Windows

1. Inspect the current folder, branch, local changes and remote before fetching. Compare the full handoff commit with the live branch. Preserve newer work. Read [the continuation guide](../continue-with-another-ai.md), [the Windows transfer guide](../device-continuation.md) and [the build workflow](../windows-continuation.md). Check Flutter 3.41.4, Java, Android SDK, ADB devices and actual app signatures. No reinstall is needed just to resume. Apple signing and native builds need a Mac.
2. Resume with the cover and lyric checks at the end of this report. Preserve the [verified 600 additions and all 2,081 files](2026-12-28-lyric-transfer.md). The Pixel checked 46 additions, leaving 554 across 33 folders. Do not repeat the copy.
3. Keep the [prior 25 and 13 device results](2026-12-28-apple-devices.md) separate. The owner saw automatic Mango lyric rollover on both remotes and a successful iPhone transfer to the Watch then. The long recording at 06:50 of 09:54 was never confirmed on those Apple devices. Verify the actual recording and duration first when testing resumes.

## Why the Pixel comparison matters

* **Physical evidence from before these changes.** [Pixel 9a on phone build 25](2026-12-27-offline-media.md#remote-25-28-december-hkt) showed the correct picture on 73 of 73 Apple Music queue rows, with 16 distinct reference pictures. Its Mango queue showed 35 of 35 with a single shared album image. This establishes coverage for those queues only. It says nothing about an unopened playlist or a different song list.
* **Recover.Me before this work.** The earlier [restart check](2026-12-28-apple-devices.md) verified 99 preview files and 20 separate Player images. Access to the protected preview cache initially failed while the iPhone was locked and worked after unlock. One connected Apple Music cover matched. No equivalent iPhone count of those same 73 rows was collected. There is no evidence that all missing pictures have one cause.
* **Code comparison.** Both phones send the same shared Flutter queue request. It offers up to 24 known picture prefixes. Both native bridges preserve the row keys, payloads and page boundaries. A cold page can deliver five new pictures, and a page with repeated or known artwork can hold up to 12 rows. iOS and Android derive their own local cache partitions from their player connection. A populated Pixel cache cannot supply the iPhone. No cache was copied between devices.
* **iPhone unlock.** The bridge checks protected data availability before returning the cover directory. If the first lookup is unavailable, the next foreground visit joins any unfinished lookup and retries unavailable storage. A healthy cache avoids another scan. This fixes a possible recovery gap. Actual Bluetooth restoration during lock still needs a device check.

## What changed

* The iPhone restored the offline title without its image. Both Apple clients now verify the saved player's local cache partition and the full SHA-256 of the last picture before displaying it beside stale metadata. A pre-update snapshot without this binding needs one verified connection. A saved picture grants no control.
* Apple Music's numbered album rows previously drew only numbers. They can now show the verified album image while keeping the track numbers. An opened playlist without its own cover can use a representative from its first page. This is a separate display association. It cannot give another recording the playlist's picture or replace the owner's saved choice.
* Mango's native browser previously discarded public images. The updated Companion and shared phone UI support authorized public thumbnails on the exact category page. Direct Music folder previews can try up to four files in the same folder when the first has no image. Individual file pictures remain specific to those files.
* A requested Apple Music song list or assisted Mango playlist can fill gaps from the public queue. This requires enabled preview access and a complete, unique, ordered match of song and artist credits. Mango must also agree on positions and size. The Companion rechecks the player, queue and image URIs before replying. No new Apple Music screen read is initiated. A representative for an opened Mango playlist stays tied to its verified parent.
* Watch 13 omitted artwork. Watch 14 opts in separately for each approved connection. It asks for a missing thumbnail only while active, after the live state check and when other requests have finished. The image is a maximum of 1,700 bytes and is shown at 32 points beside the title. A legacy Companion leaves the compact text layout intact. The Watch still has a player and lyrics reader, with no playlist browser.

## Apple Music on iPhone

The owner sees missing images in Player, Library and Queue and also sees missing lyrics or an error. The owner chose automatic Traditional Chinese translation when available, timed following for a matching recording, and an explicit Apple Music button. No previous hardware result establishes why a particular song failed.

* **Player and Queue.** When no public playback bitmap is available, Companion can try the current metadata's local Apple artwork descriptor once. It needs a connected, approved image recipient, enabled previews and the supported public provider. It checks the recording and descriptor again after reading. Queue pages with an embedded bitmap and no image link can use that bitmap after revalidation. Neither requires Apple Music screen access.
* **Lyrics.** Open Lyrics once. The phone checks its saved copy and the allowed offline sources. A matching LRC follows its actual timestamps. The iPhone can add Traditional Chinese below the original line, keeping provided translations, rests and word cues. Conversion of Simplified Chinese runs locally. Other supported languages use [already installed pairs](https://developer.apple.com/documentation/translation/translationsession/init(installedsource:target:)) on iOS 26 or later. No model download, network fallback or replacement of the saved copy. Without an available translation the original stays readable.
* **When a file is missing.** Read Apple Music lyrics is now the first source action. It can wake the player and reads the visible text only after a tap. A blank spacer should no longer reject the other lines. The phone keeps a translation beside the original when the DX340 can prove both belong to the same row. A long plain paragraph can wrap without losing the whole view. The caption explains that the panel supplies no line timing. A separate folder retry cannot open the Apple Music panel.
* **Timing limits.** The original and translation share a timed file's cue. A panel excerpt cannot provide a full timed transcript or automatically refresh when the song changes. Do not fill a studio recording from a different concert take. A missing matching file remains a real possibility, as in the [previous Apple Music example](2026-12-27-offline-media.md).

## Local checks

These checks used synthetic images and local fixtures. No hardware or CI result is implied.

* **Passed · Companion.** Gradle 8.14 offline with `:source-adapters:testDebugUnitTest` passed 101 checks from `AppleLyricsTest`, `ApplePlaybackPictureTest`, `LibraryArtworkTest`, `MangoLyricMatchTest`, `MangoPlaylistUiModelTest`, `MusicCatalogTest`, `NativeBrowsePageCacheTest`, `QueuePagesTest` and `StateChangesTest`. All nine `:host-app:testDebugUnitTest` checks in `AppleLyricsReaderTest` passed. The 110 total includes the earlier 64. The host and controller Kotlin debug compiles and `:host-app:assembleRelease` passed. The unsigned Companion APK has a valid ZIP, manifest and bytecode. A Kotlin visibility warning in `ApplePlaylistControls.kt` predates these changes. Public Android provider reads and transfer time need real hardware.
* **Passed · Watch package.** The unsigned Xcode Release build for generic watchOS succeeded. `scripts/mac-iphone-tests.py watch-package` verified Watch 0.2.0 (14), the launcher and parent app identity. This Mac has no watchOS Simulator runtime installed.
* **Passed · Apple shared logic.** The filtered `swift test --package-path apple` run passed 14 tests. This covered playback artwork, saved player identity, small JPEG decoding, deferred reads and short Watch wake replies. The request schema passed 18 focused checks for opt-in and legacy requests, including invalid flag types.
* **Passed · Shared phone.** Flutter 3.41.4 ran 1,272 selected tests across 22 files on the Mac with two workers and a two-minute test timeout. Volume tests were excluded. The first broad run found a test cleanup race and missing file guidance on both phone layouts. The fixed suite passed in full, including both library layouts, album numbers at large text sizes, missing art, stale or malformed references, interruptions, lyrics in both languages, missing translation models and song changes after locking the phone. The translation replies in the Flutter tests were simulated.
* **Passed · Queue restart fixture.** A new synthetic JSON test supplied 73 songs in order, with 16 distinct JPEG digests using a generated test pattern. All 73 rows matched the expected bytes on a cold read, a restart with references only and a restart with no provider pictures. The two restarts transmitted no JPEGs. Separate tests covered unlocking during and after the first unavailable directory lookup without opening the source again. These are app logic checks, separate from the Pixel screenshot comparison.
* **Passed · Swift conversion on macOS.** The same production Swift routine converted the Simplified Chinese sample, preserved a blank row, handled Traditional input and rejected an overlong input. No Apple language pack was downloaded. A different language pair still needs verification on an iPhone with both languages installed.

* **Passed · Static analysis and layout.** Flutter analysis reported no issues. A macOS SwiftUI rendering of the Watch song header used 150 and 181 point widths. This checks the component with fixtures. The physical watchOS display and Bluetooth transfer still need observation.

## Limits and next physical check

No current physical coverage count is available for these changes. A source with no accessible cover, a changed key, a different player, an ambiguous match or a damaged image can still leave an icon or text. Previous Pixel queue results covered particular lists only. Do not extrapolate those results to every Apple Music download or Mango folder.

When the owner resumes hardware checks, verify the installed identities, app versions and signing match before any in-place update. Use the existing personal direct-install workflow. Never uninstall or reset an app. Preserve approvals, pairings, permissions, volume, Mango, Apple Music SD downloads, all 2,081 lyric files and the backups. No recopy or volume testing.

1. On a paused track with an image available in public metadata, compare the title and picture on the iPhone and awake Watch with the source. Confirm both remotes keep their approvals. Let an existing song change clear the previous picture before the new one arrives.
2. Compare the iPhone and Pixel on the same paused Apple Music queue with the same order. Record unique items, how many have correct images and which rows show icons. Repeat after restarting each remote. Check Library separately with preview access as already configured. Look at numbered album tracks, a playlist without a header, Mango categories and a folder with a blank first track. Verify missing and duplicate recordings keep the appropriate fallback. No automatic navigation of Apple Music.
3. After a successful live read, reopen the remotes away from the player and verify the stale label and correct image together. Reconnect and verify the same list and the owner's personal cover choices. Keep the outstanding long-track clock comparison and the remaining Pixel checks separate.
4. With a matching Apple Music LRC, check the original and Traditional Chinese together across a cue and a song change. For an unmatched song, verify the button order and leave the player asleep unless the owner explicitly chooses to read the panel. No volume tests or online search.
