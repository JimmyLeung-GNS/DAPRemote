# 27 December 2026 · Mango time after reconnecting with the player asleep

[Redacted measurements](2026-12-27-sleep-refresh.json) · [Earlier transfer and sleeping changes](2026-12-27-slow-lyrics.md) · [Steps for the physical iPhone and Watch](2026-12-27-slow-lyrics.md#physical-apple-checks)

## What was still wrong

An already connected reader could show **06:50** from the visible Mango timer while an ordinary Android state refresh for that same song reported **09:54**, its full duration. A new reader joining with the display off would have no visible reading to correct the lyric highlight. The previous fix recognized a natural change only when Companion had enough information about the previous recording.

**Reproduced in a focused test.** Used the earlier item 8 callback of 263,310 ms and the measured 06:52 and 06:53 samples from 33B. With the previous recording deliberately omitted, the earlier clock returned no correction. Three regression cases failed before the fix. The synthetic late attachment is separate from restarting just the phone on real hardware.

**Changed on Companion.** Companion keeps a cue estimate for the exact playing callback when two fresh, advancing visible Mango seconds agree with each other and differ from the projected position by more than 1,500 ms. It reuses this estimate on matching state refreshes and lyric clock samples. A single, repeated or unrelated second cannot set the estimate. A changed playback callback or mismatching projection cannot use it. It preserves fractional precision when the original clock is close. The separate two-minute limit for proving a natural queue transition remains. See [protocol](../../protocol/specification.md#visible-mango-timer-optional-v1).

This does not read a sleeping screen. A playing reader without a visible timer shows dashes. After three seconds without an update an existing timer shows **Last**. Only the lyric highlight follows an estimate. If Companion missed the transition and there are no reliable seconds from this recording, a bad Android estimate can still be uncorrectable.

## Physical Android devices

| Device | Installation |
| --- | --- |
| iBasso DX340, Android 13 | Companion 0.1.0 (1) `d3538293601902f31566856ec40c7e28e741b3c7dd09a1485f3f81c59f75d567`. Mango 4.1.37 (240) and Apple Music 7.1.0 (1635) unchanged. |
| Pixel 9a, Android 17 | Shared Remote Release 0.2.0 (13) `388e24598d3507b8f4ae314a325c15b591467c379d592e1d28ef0aa507a638fc` remained installed. |

**Verified.** Matched the original signer, installed package and candidate before replacing Companion in place with `adb install -r`. Verified the resulting APK. First ready check at 2.890 seconds, display off and one subscriber. Only the Companion APK changed in the compared inventory. No phone or Watch production code changed in this follow-up.

These sessions used Bluetooth, shared local files, a saved copy and the existing wired headset route. USB supplied power and ADB observation and input. Network interfaces were available. No internet lyric lookup, automatic Apple Music screen inspection, storage change or physical volume command. This is playback state and display evidence. Hearing, quality, strict cellular-off operation, street accessories and uninterrupted unplugged sleep remain separate.

### 38A · Restart the phone app during playback

**Passed on the Pixel.** The DX340 display stayed off. The twelve stable inspections all had the expected title, artist and matching lines, with no distinct neighboring words. The nine checks of item 22 also showed **Saved offline**. All twelve showed dashes for the unavailable direct timer.

1. Started at item 21 paused at 48,062 ms. Left Lyrics open through the change to item 22. The reader automatically showed the saved version with five matching lines.
2. Returned from Home after a six-second wait, same process. Observed no lyric request while away. The return brought one state refresh, zero file reads, six matching lines and the 34,100 ms cue.
3. Stopped the Remote process on the phone while item 22 played. Launched the app again. The new process reconnected automatically. First ready check at 6.297 seconds. Opened Lyrics once after terminating the app. The saved copy returned with eight matching lines, then highlights at 60,480 and 67,030 ms and the instrumental break. No new file request for the saved copy. This does not establish automatic reopening of a page after process death.
4. Left the reader open through 22 → 23. One new local lyric request. Ten and eleven matching lines with the 8,963 and 17,062 ms cues. Paused at 22,661 ms and restored item 21 at 48,189 ms. Apple Music remained paused at 33,185 ms.

### 39A · Second connection interrupted

**Failed.** The existing approved, encrypted Windows diagnostic client used the Watch profile to read state, timer events and matching Music files. It made no playback requests. The Windows link closed 36.657 seconds into the observation after six valid timer events. The Pixel stayed subscribed. The two physical screens showed 00:07 then paused at 00:08 on item 7 (8,969 ms), with the expected lyrics.

The DX340 logged the Windows controller connection at 04:41:17.358 HKT and disconnection at 04:41:57.076 with reason 34, or [0x22, LMP Response Timeout / LL Response Timeout](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core_v7.0/out/en/architecture%2C-change-history%2C-and-conventions/controller-error-codes.html). The same peer reconnected at 04:41:58.404. Cleanup ended with one subscriber. The log identifies the timeout. Its cause is unknown. The earlier 35A interruption lacks equivalent attribution. Neither observation is an Apple Watch result.

### 39B · Repeat with the Pixel reader left open

**Passed on these Android devices.** Started again on item 7 at 8,969 ms with the same approved Windows observer, MTU 517. The Pixel followed 7 → 8 → 9 without reopening. All **42** inspected screens showed the expected title and artist. Forty had matching words and two showed **Reading**. No distinct neighboring lines, manual reopen prompts or missed UI inspections. Of **79** paired clock captures, **59** matched exactly and **20** showed the Pixel one second behind. Two uncertain regular pairs and all 20 faster pairs were inspected visually.

* **06:50.** Visual checks of all ten paired digit captures around 06:50 and all ten after wake agreed within one second. At 06:50 on Mango, Pixel showed 6:49. The capture midpoints were 164.5 ms apart. Then 06:51/6:50, followed by 06:51/6:51. After wake the first pairs were 08:12/8:11, 08:13/8:12, 08:14/8:14. The earlier 35B run caught an exact 06:50 and also a two-second lag during transfer. Neither run establishes perfect synchronization.
* **Asleep.** The second link made seven `GET_STATE` requests during the first sleep. All retained the same revision, progressing from 419,556 to 478,352 ms. The Pixel showed **Last 6:53** on all seven checks. Its visible highlights matched 422,330, 431,760, 439,180, 448,580, 460,810, 469,550 and 480,200 ms. Each screen inspection followed the corresponding response. The time differences are not measurements of playback error.
* **Transfer.** For the 18,066-byte local file the Windows client received 7,388 compressed bytes in 21 fragments. The request took 16.047 seconds, including 11.703 between first and final fragments. Timers for 12, 14, 16, 18 and 20 seconds arrived between fragments. Of the 1.688 seconds between the last interleaved timer and the next timer, 1.203 were spent finishing the file and 0.485 followed completion. The [preceding measurements](2026-12-27-slow-lyrics.json) now separate those two intervals too. Neither test exercised the extended deadline on hardware.

The Windows observer received all three files byte-for-byte in 6.406, 16.047 and 4.578 seconds. The Android session snapshots for the next two songs carried 263,242 and 593,311 ms. The corresponding Companion states used **274 and 203 ms**. First completed Pixel inspections with matching words were 15.443 and 12.362 seconds after observing the respective changes. Those times include observation delay.

The player went back to sleep on item 8. The Pixel held **Last 9:04** through three checks, then showed dashes for the new item. The sleep marker stayed unchanged through the change. The +3.622 s check had no old words. At +12.362, +19.442 and +28.332, eight matching lines were visible along with the instrumental break. The first nonblank cue starts at 29,362 ms. At +37.152 the selected words matched 35,762 ms. The +45.872 check matched words at 43,347 ms which also appear twice later. Paused at 50,698 ms.

### Swift replay of the Windows frames

**Separate software evidence.** The portable reader handled 788 frames, 736 messages, 715 valid timer events, zero invalid timers, two clears and three files with 49, 188 and 42 timed rows. At the midpoint of the physical 06:50 capture the replay showed 06:49. Windows received the 06:50 event 284.7 ms after that midpoint. The diagnostic client disconnected at the end. The immediate count still showed two subscriptions. The next check before restoration showed one.

Across fourteen sleeping comparisons, both the earlier and current Swift logic matched the Pixel's visible cue in **13/14** at midpoint and **14/14** somewhere in the capture window. On the 2.563-second inspection where they differed, the midpoint still matched the 561,690 ms cue. The 563,970 ms cue displayed on the Pixel was reached by the final sample. An exact cross-device cue time cannot be resolved from this capture. The replay uses captured frames, simulated timing and a known matching file. It does not show a Watch receiving Bluetooth data.

## Restored device state

Verified twice. Mango paused on the original item 21 at **48,126 / 59,999 ms**, 64 ms after the post-update baseline. Apple Music remained paused at **33,185 ms** and was selected again in Remote. One subscriber, player display off. App identities, bonds, approvals, permissions, player preferences, radio settings, route, storage and mount inventory matched. Apple Music’s last verified destination remains SD Card. No private downloads or concert files were opened for modification.

Keep these installations unless there is another concrete fix. Verify both APK hashes and original signers before any replacement.

## Automated checks

* **Windows, Android.** Ran the Gradle wrapper in `android` offline with the non-volume filters on `:core-protocol:test`, `:host-app:testDebugUnitTest`, `:source-adapters:testDebugUnitTest`, `:controller-core:testDebugUnitTest` and `:library-cache:test`. The XML results are 169 + 250 + 373 + 27 + 7 = **826 passed** with no skips, including 20 Mango clock cases. Companion debug assembly passed. Lint reported no errors, 41 host warnings, one source warning and none in controller or BLE.
* **Flutter 3.41.4.** `./scripts/test-phone-lyrics.ps1` verified locked offline dependencies and clean analysis. Passed **405** selected cases and **four** iPhone presentation fixtures. The new shared Android and iOS widget cases check that a corrected state restores the cue, stale time remains labeled and a second from an old grant cannot populate a new one. The earlier broad simulated-filter mistake is [recorded separately](2026-12-27-slow-lyrics.md#automated-checks).
* **Swift 6.4.4.** Parsed 28 files on Windows. `./scripts/test-swift-protocol.ps1 -LyricsOnly` with local zlib passed **46** portable tests including the same corrected position, stale label, fresh link and seek cases. These are logic checks.
* **Earlier GitHub evidence.** On [17c5b79](https://github.com/JimmyLeung-GNS/DX340Remote/commit/17c5b79b2ee60c6e8cba381371ad36f184591000), [native Apple](https://github.com/JimmyLeung-GNS/DX340Remote/actions/runs/52000984612), [shared phone](https://github.com/JimmyLeung-GNS/DX340Remote/actions/runs/52000984589) and [Mac preparation](https://github.com/JimmyLeung-GNS/DX340Remote/actions/runs/52000984580) passed. Verified run IDs, SHA and archive digests. 118 Swift tests and 1,912 Flutter tests passed in their respective suites. Both iPhone simulator runs checked a same-process return on a different song. The Watch simulator matched the saved offer digest, accepted the right recording only, and exercised three synthetic changes and a dim/raise. It used a simulated Series 11, 46 mm on watchOS 26.5. Verify the newer commit separately.

## What still needs real devices

* **iPhone and Apple Watch.** The last confirmed physical installations were iPhone 15 Pro (Recover.Me) on iOS 27.4 build **2** and Series 8 on watchOS 26.6.1 build **6**. Check the installed versions on the authorized Mac before updating. Use shared iPhone Release and LyricsLive **0.2.0 (13)** and Watch and launcher **0.2.0 (11)**. Follow [the physical checklist](2026-12-27-slow-lyrics.md#physical-apple-checks). Include a saved local choice after restart, explicit **Send to Apple Watch**, actual receipt, visible cue, natural change and foreground return on both. No Mac signing, device installation or WatchConnectivity delivery was tested here.
* **Coverage.** The [checked Apple Music recording](2026-12-27-slow-lyrics.md#home-restart-and-missing-files) retained its cached cover on Pixel 13 and had no matching offline lyric file. Changing the timer cannot supply missing words. No general claim about Apple Music or Mango coverage.
* **Repeatability.** Compare elapsed time under long transfers. Keep a failure or a late highlight separate from an absent local file. Preserve both the second client's interrupted run and its repeat. The cold Companion attachment case needs independent physical confirmation if it recurs. Do not reset approvals, interrupt playback or force a service restart to manufacture that case.
