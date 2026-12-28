# Apple devices after the 28 December Mac handoff

**Earlier session.** This report documents builds 25 and 13. See the [later Windows handoff and installed versions](2026-12-28-cover-recovery.md) for builds 26 and 14 and the updated Companion.

**Installed and launched on the owner’s devices.** Recover.Me now has the shared iPhone app and LyricsLive 25. The Series 8 has the Watch app and launcher 13. Both retained the approved player. The DX340 became available over USB later in the session. The two remotes connected together over Bluetooth.

The Mac started with a clean checkout at `c1b199f`. After fetching, the checkpoint branch fast-forwarded to [`da8307a45fd3ac024bcd65cd3bb237800bf23825`](https://github.com/JimmyLeung-GNS/DX340Remote/commit/da8307a45fd3ac024bcd65cd3bb237800bf23825). This report supplements the [Windows handoff](2026-12-28-mac-handoff.md) and [file transfer record](2026-12-28-lyric-transfer.md).

## Signed builds on the Mac

**Verified.** Apple silicon, macOS 27.3.1, Xcode 27.2 (27B52), Flutter 3.41.4 at `ff37bef603469fb030f2b72995ab929ccfc227f0`, Dart 3.11.1. The project preflight passed. The installed-version query used only Recover.Me and the paired Series 8. Both devices had a saved approval and automatic reconnection enabled. Raw app and device data stayed local.

The build used a separate clean clone of that commit. Locked Flutter dependencies resolved offline. A signed Xcode Release build used the shared app's `lib/main.dart` and the existing identifiers and Gamenoodlesoup Ltd development profiles. The checks covered both apps and both extensions, executable architectures, code signatures, matching certificates from the earlier signed builds, device coverage and expiry. The local development certificate was valid through 28 July 2027 and the profiles through 23 December 2027. Both signed bundles and the clean source tree matched the build receipts before installation. No registration or upload was needed. The phone build still reports a Swift isolation warning for `PhoneBridge` conforming to `FlutterStreamHandler`. This becomes an error under Swift 6 language mode.

| Executable in the local signed release | Build | SHA-256 |
| --- | --- | --- |
| Runner | 25 | `d6dedc315443068d41e0cf055ff8cd191f1b1937d985a5c60b066392a4203ef4` |
| App.framework/App | 25 | `ed7911d17a3ce525dd274eef023a0ce8af286eb1b7bab6e0cddfd5e660db4ca2` |
| LyricsLive | 25 | `e56064df789e5c457c5b4f6f82738d427ebb3d41e49ca55834e55b68f69d7119` |
| DXRemoteWatch | 13 | `226e965c0e5408c9611f74435dc818e1418623f077dcfd40000374a1e091197b` |
| DXWatchLauncher | 13 | `69679dfd074f3f73ece94986a80cd83fe792b4cadfded09c8ef80b583eed8b5f` |

## Physical Watch

**Verified on Apple Watch Series 8, watchOS 26.6.1.** The app updated wirelessly in place from 0.2.0 (6) to 0.2.0 (13). The project check verified the Watch package, independent operation, companion iPhone identifier and embedded launcher 13. The Watch reported build 13. Its running process matched the installed path and launch result. The approval, saved name and automatic reconnection preference matched the earlier installation. The watch-face shortcut itself was not exercised.

**Storage scope.** The Watch retained last-song metadata. No playback image directory was present. The Watch build skips fetching artwork in `RemoteConnection`. It uses a direct Bluetooth session for player status and local lyrics and accepts phone lyrics for the active recording only.

## Physical iPhone

**Verified on Recover.Me, iPhone 15 Pro, iOS 27.4.** Remote 0.2.0 (2) updated in place to 0.2.0 (25). The filtered device readback confirmed the installed app build. The signed package contained LyricsLive 25. The app process ran after launch, and restarting only Remote produced a new process for the same installed app. Its saved player identifier, name and automatic reconnection preference matched the pre-install snapshot.

* **Verified storage on the phone.** All 99 preview JPEGs and their index matched the original SHA-256 values after opening build 25 and after a fresh process launch. The first read while the phone was locked could not access the protected cache. It succeeded after unlock. The independent Player image cache contained 20 JPEGs after restart. Every file matched its content hash, including the key in the last song's metadata. Local checks used temporary files and retained no images from the phone.
* **Verified on screen.** After restart, the iPhone showed the Player controls, Lyrics, and the elapsed time and length matching the paused Apple Music state. The cover shown in the 112-point Player image matched the cached JPEG for that state. A local comparison of the image interior gave a mean absolute channel difference of 9.4 on a 0–255 scale, against 80.95 for an adjacent region. This verifies one displayed cover with the network available. Strict offline operation and the source of the image bytes at render time remain unverified.
* **Verified after saving a local choice.** The original app-local lyrics folder was empty. On Mango item 21, the owner used **Save offline**. The local file matched the approved player, source and recording. Its 19 timed cues and byte digest survived a restart of Remote with a new process ID. The owner reopened the saved lyrics. The Player cover matched the cached image before and after this restart. The owner also saw a song without a cover while disconnected. Artwork with an authorized player and the disconnected summary are separate cases.
* **Not tested on hardware.** The presence of LyricsLive in the signed package does not establish a working Lock Screen activity.

## Physical DX340 and two Apple controllers

**Verified.** The iBasso DX340 ran Android 13 with Companion 0.1.0 (1), Mango Player 4.1.37 and Apple Music 7.1.0. The installed Companion APK SHA-256 was `279819a80571804e5a72608d5d8591804cdd9378e53ff5d8ed8dbf5113d86882`. Its signing certificate matched the trusted prior build. No reinstall was needed. The five saved approvals were present. A read-only count found 2,081 LRC files in shared Music. The [Windows verification](2026-12-28-lyric-transfer.md) covers file contents. No files were recopied.

**Connection and timing.** With the player nearby, the authorized iPhone showed the connected Player after launch. The cached Apple Music position matched Android’s paused session at 182,542 ms. The owner switched to Mango on the iPhone. Companion saw two controllers. Both remotes matched the paused track, recording identifiers and 2,247 ms position for Mango item 21. The visible Mango clock showed 00:02.

**Send to Apple Watch, owner verified.** Both readers opened the lyrics for item 21. With the Watch awake, the owner used **Send to Apple Watch** and saw “Lyrics opened on your Watch” on the iPhone and the **iPhone** heading on the Watch. Xcode could not independently read the Watch display during this transfer. Delivery with the Watch asleep and rejection during a song change remain untested on hardware.

### Natural changes from item 21 to 25

* **Verified live and stale times.** While playing, separate, overlapping captures of the Mango timer and iPhone Lyrics both showed 0:05 and then 0:15. The phone marked these readings **Synced**. The DX340 went to sleep at 18:21:24 HKT. The display was off. The phone still showed **Last 0:20** more than 25 seconds later.
* **Verified on the player and iPhone.** The same sleep timestamp held across 21 → 22 → 23 → 24 → 25. The iPhone received the new recording and lyric keys at each change. The previous track's final Android position could appear briefly beside the new track. The first observed iPhone estimates were 223, 237, 232 and 265 ms respectively. The reader marked the timing as estimated and the highlighted area changed during item 23. No one tapped **Open current lyrics**. The phone temporarily left the foreground on 25. Returning to the existing process showed the reader loading and then displaying the new lyrics.
* **Owner verified on both screens.** Both readers switched automatically after item 21. On a later wrist raise the owner confirmed the song and lyrics matched. The stored Watch state initially still referred to item 21. A later active refresh matched item 25, including its source, recording keys and paused position of 25,583 ms on the DX340, iPhone and Watch. The owner read **00:25** on the Watch. Individual Watch updates and every highlighted line while the wrist was down were not independently observed.
* **Controls.** The owner reported read-only or missing Watch controls and later confirmed that control returned. The cause is unconfirmed. No volume command or volume test was performed.

## Separate automated checks

**Local.** The preflight, 21 version and build receipt tests, and eight simulator evidence checks passed. Xcode built the two releases separately through the Mac’s shared build launcher. The `installed-versions` command used filtered device queries with private local identifiers before and after installation. Both results changed from `DIFFERENT_VERSION` to `MATCHING_VERSION`.

```sh
python3 scripts/mac-iphone-tests.py preflight
python3 -m unittest scripts.test_mac_iphone_versions scripts.test_mac_iphone_receipts
python3 -m unittest scripts.test_mac_iphone_lyrics
python3 scripts/mac-iphone-tests.py installed-versions --iphone "$IPHONE_ID" --watch "$WATCH_ID"
python3 scripts/mac-iphone-tests.py watch-package --app "$WATCH_APP"
```

**GitHub at the source commit.** Verified run revisions and the downloaded evidence archives against their GitHub SHA-256 digests. These runs started independently of the physical device installation.

* [Native Apple](https://github.com/JimmyLeung-GNS/DX340Remote/actions/runs/52262012386) passed 121 Swift tests and verified the Watch and launcher 13 package.
* [Shared phone](https://github.com/JimmyLeung-GNS/DX340Remote/actions/runs/52262012156) passed analysis, 2,247 Flutter tests, the arm64 unsigned iPhone release check, LyricsLive 25 and the simulated Live Activity start, update and end. The iPhone capture showed `Last 6:50` of `9:54` with the expected highlighted line. An app switch changed recordings and returned in the same process.
* **Regression cases in those totals.** The logs include 29 Watch lyric tests, 197 reader tests using the iOS platform setting and 89 artwork restart tests. They cover a false end time, a frozen Mango clock, old replies arriving after a song change and continuing after a missing file. Separate Flutter tests exercised Watch reply messages, a song change during a send and suppression of a late acknowledgement.
* **Simulated transfer and recovery.** The iPhone simulator reopened the saved six-line test choice on a new launch. Its offer digest exactly matched the offer used on a Series 11, 46 mm watchOS 26.5 simulator. The Watch reader exercised three simulated track changes, a 135-cue file arriving before a timer reading, `Last 06:50`, acceptance only for the right recording, no-match recovery, reconnect and wrist return. The captured Watch header changed to **iPhone** with the selected line and its translation. The test deliberately supplied the serialized offer to the reader without using WatchConnectivity. It cannot prove real delivery or a sleeping DX340.
* [Staged preparation, attempt 1](https://github.com/JimmyLeung-GNS/DX340Remote/actions/runs/52262012179/attempts/1) **failed** after clean analysis, 2,247 passing tests and a completed simulator build. All 15 samples across two initial launches showed only the status bar. The final Runner was still listed. The captured screen was black behind the clock. The cause remains unknown. The independent shared-phone job passed its screen checks.
* [Staged preparation, attempt 2](https://github.com/JimmyLeung-GNS/DX340Remote/actions/runs/52262012179/attempts/2) **passed** on the same commit at 18:07 HKT. The archive passed its checksum and contained 53 screenshots. The run passed 53 preparation tests, static analysis and 2,247 Flutter tests. The normal and restored Player captures both showed the expected simulator Bluetooth-unavailable page. Neither needed an internal launch retry. The synthetic reader showed `Last 6:50` of `9:54`. The reopened six-line document and its Watch payload matched the shared-phone run byte for byte by SHA-256. The earlier black screen did not recur. The cause remains open.

### Stopping point at 18:35 HKT

**Long recording not tested on hardware.** The owner reported selecting row 8. The subsequent DX340 and iPhone readings still identified item 25, paused at 25,583 ms of 219,999 ms. The visible Mango clock and phone reader both showed 0:25. There was no confirmed transition to the 9:54 recording. This does not establish the cause or a queue defect. The owner ended testing. No further playback was requested.

## Coverage and remaining physical checks

The tests used the saved Bluetooth sessions and local content. No radios or network settings were changed. An internet outage was not simulated. Playback observations cover source state and elapsed time. Headphone audibility and audio quality were not measured. Apple Music stayed paused in the playback samples. No online lyric search, automatic Apple Music screen read, volume test, new pairing, app removal or store upload was performed.

1. When testing resumes, confirm the selected queue item and duration on the DX340 before measuring. Compare 06:50 of 09:54 on both remotes with Mango’s visible timer. Check **Last** when the timer disappears, recovery when it returns and the [7 → 8 → 9 transition](2026-12-27-slow-lyrics.md#physical-apple-checks) with the display off.
2. Check a verified new sidecar and distinguish a studio single from a longer concert recording. Keep all 2,081 files in place. The Pixel was unavailable. Its [46 checked additions and 554 remaining across 33 folders](2026-12-28-lyric-transfer.md) are unchanged.
3. In a confirmed offline setting, recheck displayed artwork and a saved recording with Bluetooth connected. Check the watch-face launcher and Live Activity separately from package validation.
