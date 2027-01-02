# A saved player returns after the phone stops trying

2 January 2027, Hong Kong time. Windows follow-up to [Remote 44 and DX180 readiness](2027-01-01-dx180.md). Remote 45 is a local phone build. The [six successful hosted runs](https://github.com/JimmyLeung-GNS/DAPRemote/commit/0ad1d59ff15bbf8d9fbde6b3c8b476e9f5f495f5) cover the earlier Open Playlists checkpoint. The Pixel was on 42 during these observations. See the [subsequent in-place upgrade and tests on the physical Pixel 45](2027-01-02-pixel45.md).

## Physical observation on Remote 42

**Failed while left open, recovered on reopening.** The Android 17 Pixel 9a still ran Remote 42 (`497f07ee45ee`). The Android 13 DX340 still ran Companion `4491bc7adfab`. When the player returned, the Pixel had stopped waiting. The last long Bluetooth registration had ended at 19:55:58 the previous evening. Opening Remote from Home restored the existing approval within 2.95 seconds without tapping Connect or touching the player. See [the exact sequence](2027-01-01-dx180.md#physical-dx340-return--2-january-01270133-hkt). This explains a failure to recover after an absence. It does not establish what caused the initial drop.

**Follow-up observations.** At 02:44 the Pixel still showed the channel opened at 01:32:04. At 03:10 and 03:18 the new [read-only Android check](../distribution-and-player-compatibility.md#check-a-live-android-link-without-opening-the-apps) counted one registered phone connection and two player connections. At 03:18 the player reported ages of 6,379,922 and 1,477,096 ms. The older channel agrees with the Pixel return. The other channel changed during the night. Its identity is unknown. These are individual observations with Wi-Fi enabled, separate from the offline lab.

**Diagnostic regression.** Three new tests reproduced false counts on duplicate registration IDs, duplicated channels and conflicting counters in artificial dumps. The corrected reader reports unknown for ambiguous input. At 03:23 and 04:06 the live reader again counted one on the Pixel and two on the player. At 04:06 the older channel had been open for 9,233,702 ms, consistent with the 01:32 return. No address, raw app table or user content is included in its result.

**Unchanged.** The player retained its five approvals, nine bonds and mounted storage. The phone and player kept their apps and settings. No playback, volume adjustment, Apple Music browsing, artwork scan, lyric lookup or storage operation was part of this check. Windows still detected the DX180 on WinUSB without an eligible ADB interface. No driver changes were attempted.

## What changed on the phone

* After the normal retries for an approved player, Remote keeps one passive system connection request open while the phone app is visible. In 44 that last wait ended after three minutes. Returning much later could leave the screen disconnected until the owner reopened the app. Initial discovery, handshake limits and Watch timing are unchanged.
* Leaving the foreground ends this last wait. Cancel prevents automatic return until an explicit connection. A deliberate switch retires the previous request. Turning Bluetooth off clears old choices. Android rechecks the actual saved bond during recovery. A failed connection cannot authorize a different player.
* A search for other players still takes ten seconds. Its choices expire one minute after a successful search. The current connection or wait stays in place. **Search again** refreshes the choices only on request. Neither the displayed names nor expired rows can select another controller or replay a command.
* The [shared timing fixture](../../protocol/fixtures/saved-player-return.json) separates the phone's visibility rule from the Watch's time limit and the observer's measurement window. The [phone runbook](../phone-reliability-runbook.md#returning-to-the-saved-player) covers the hands-on checks.

## Android 15 lab

**Simulation only.** Read-only emulators used a local Bluetooth radio without guest internet or audio output. The two approved virtual players had the same advertised name, different identities and phone-only labels **Pocket** and **Studio**. They ran the existing Companion. No real player, headset or phone participated. Local reports and radio traces are under the ignored `artifacts/jan01-dx180/` directory. Do not distribute raw device data.

### First 45 build and stop conditions

The virtual phone upgraded from 44 to `3bbfca24ee8c`. With Pocket unavailable for over 324 seconds, the last wait was still active after 220 seconds. Starting Pocket restored only Pocket within 4.67 seconds, including launch and observation. Studio remained available but unselected.

* **Home with choices visible** ended the late wait. Only Pocket returned when the phone app reopened.
* **Cancel with choices visible** left both players detached, even after Pocket returned and the phone app reopened. Explicit Connect restored Pocket.
* **Choose Studio** during that wait connected only Studio. Bringing Pocket back did not switch the phone.

These cases used the first build. The expiry and output checks below used the subsequent build with the same version number. Use the file hash to distinguish them.

### Final 45 build

The virtual in-place upgrade to `6a98cf57b8da` reopened Studio alone. It retained both bonds and both local labels.

| Check | Observed result |
| --- | --- |
| Expiring choices while connected | Pocket was visible 64.640 s after the search tap and absent at 74.609 s. **Stay with Studio** kept the same position and the connection stayed up. **Search again** and a deliberate choice connected only Pocket. |
| Virtual phone radio off and on | Old choices cleared. Pocket authorized once within 2.188 s of enabling the radio. Studio stayed disconnected. |
| Virtual player radio off and on | Pocket authorized once within 2.984 s without another phone tap. Studio stayed disconnected. |
| Saved player absent for 326.75 s | **Keep waiting** and **Cancel** held their positions as the list expired. An explicit search showed Studio again without switching. Reopening only Pocket restored its connection within 4.234 s including launch and ADB checks. The phone process stayed the same. |
| Phone connection journal | The initial passive wait lasted 60,016 ms. The final wait lasted 234,641 ms. The next connection took 1,014 ms. Exactly one `HELLO` and one `AUTHORIZE` completed after the long wait, in 115 and 617 ms respectively. No previous control was replayed. |

**Observation limits.** The first phone radio assertion expected a separate heading. Android grouped the title and description. The repeated test read the grouped text and checked the connection on both sides. The first long-return observer expected a closed chooser. The preserved 24 observations include a gap from 98.797 to 179.017 seconds while the observer was corrected for **Keep waiting**. The outage continued. The phone's own journal independently recorded the wait. The 4.234 seconds include more than Bluetooth time.

### A simulated Bluetooth audio accessory

A temporary classic Bluetooth sink using Bumble 0.0.236 negotiated SBC with the virtual player. It was attached only to the isolated emulator radio. The Android audio route and device list both reflected the connection. There were **six opens, six releases and zero audio stream starts**. No source app or audio playback was involved.

Remote recorded **12 output changes**. The connection to Pocket and both app processes survived the sequence. The phone ran first in front, then behind Home. Two cycles ran with both virtual displays asleep. Reopening only Remote showed Pocket without Refresh. The simulated player retained its sleep markers. The three final adjacent exports (`route-after`, `route-detached`, `route-back`, `route-stop`) each added one output change and no new request or connection event. The exports were checked with the [connection summary](../connection-reports.md) against the same signed phone package.

This exercises output routing and Bluetooth coexistence. The virtual player reported no media session. Playback resumption, audible output, real headphones, calls and street conditions still require separate checks.

### Both virtual displays asleep for 30 minutes

**Passed, 03:01:04–03:31:04 HKT.** After removing the simulated headset and closing the spare player, both apps ran behind Home with Bluetooth on and no default network. The 61 paired observations spanned 1,800.228 seconds by collection time. The longest gap between starts was 30.500 seconds. Each sample saw both foreground services, the same processes and sleep markers, and one connection per app. The phone's link age grew by 1,800.233 seconds and the player's by 1,800.297 seconds.

The last player authorization marker remained visible in the first 55 samples. It had rotated out of the log for the last six. The link ages, session start and process checks remained available throughout. Reopening only the phone showed Pocket with the same process and the player still asleep. The ignored `airgap/hold-45a.jsonl` and its checked summary cover the timed interval. This does not establish real battery life or an unplugged street result.

**Report comparison.** The original assertion expected just `GET_STATE` but the baseline preceded Home. The untruncated exports also recorded the expected `SUBSCRIBE_STATE` on leaving the foreground. The status request started 1,817,844 ms later. Both finished successfully. There were no connection events, additional output changes, handshakes or playback commands. The recovery tool now reports counts for successful and unsuccessful requests by operation. To repeat from the ignored `airgap` directory, pass the two paths to [the report tool](../connection-reports.md#did-the-link-drop-or-did-a-source-stop-responding) with `--recovery --since route-stop.json route-wake.json`.

### Player Bluetooth off during sleep

**Passed in the same offline lab.** Kept Remote open, left the virtual Companion behind Home and disabled Bluetooth on the virtual player alone. The radio stayed off for at least 338.687 seconds, including 247.390 seconds after the observer first saw **Keep Remote open**. All 32 observations found the sleeping player's original process and service. The longest gap was 10.922 seconds. No phone action was taken to start the return.

Re-enabling just the player's radio produced one new approved connection within **2.547 seconds** including the command and polling. Pocket reappeared on Remote. Both processes, the two phone bonds and the player's sleep markers were unchanged. The phone's untruncated comparison of `route-wake.json` with `sleep-radio45a.json` shows two waits of 60,010 and 254,659 ms. It recorded one `HELLO`, one `AUTHORIZE` and no other requests. Both replies were applied. The whole recovery phase lasted 344,378 ms including the unavailable period. The 2.547 seconds only measure from enabling Bluetooth until the first observation on the player.

### Launching the phone app again

**Player already available.** Stopped the virtual Remote process, waited for the sleeping Companion to have zero clients and reopened Remote. One fresh authorization appeared within 3.766 seconds including ADB checks and launch. The phone's process changed. Its two virtual player bonds and the name Pocket survived. The player's process and sleep markers did not change. The new phone journal contains only idle, connecting and connected, with a successful `HELLO` and `AUTHORIZE`. Its connected event was 1,040 ms from the start of the new native model, a different clock from the outside observation.

**Phone opens first.** Stopped just Remote again. This time the virtual player's radio was off before the phone launch. Left Remote on Player without pressing any buttons. The player stayed asleep throughout 36 observations. Bluetooth remained off for at least 360.922 seconds, including 250.203 seconds after seeing the final wait. Enabling it led to one authorization within **2.203 seconds**. The fresh journal showed a 60,009 ms wait followed by a last direct attempt and a 255,883 ms wait. The only requests were one successful `HELLO` and one successful `AUTHORIZE`. Each restart has a new journal, so these checks used separate exports.

### Connection lost while both screens were off

**Short interruption.** Put the approved phone behind Home and turned off both virtual displays. Turned off only the virtual player's Bluetooth for at least 41.797 seconds. The player reported one new authorization within 1.531 seconds of turning it back on. Three samples confirmed the link while the phone was still asleep, through 10.672 seconds after radio enable. Both apps kept their processes. Reopening Remote showed Pocket. Comparing `restart-45b.json` with `both-early.json` revealed one 28,701 ms wait. The background subscription change, handshake, authorization and later foreground state request all succeeded. The new authorization preceded the foreground refresh.

**Longer than the background retries.** Repeated the experiment with the player's radio off for at least 133.765 seconds. The phone's connection service was still active at 76.734 seconds and had stopped at 86.156 seconds. Five checks after the radio was restored found both screens asleep and no connection, through 17.125 seconds. Waking the phone and opening only Remote restored Pocket within **4.453 seconds** measured from phone wake. The player kept its original process and sleep markers. `both-out.json` compared with `both-early.json` shows a 60,068 ms wait, a final attempt, failure, then a fresh connection. One subscription change, one `HELLO` and one `AUTHORIZE` completed. No playback or volume command appeared.

These two trials distinguish an automatic return while both devices sleep from an automatic return **on opening the phone app**. The long foreground wait is deliberately inactive when the phone app is hidden. No test enabled an indefinite background job or required the player screen to come on.

### Android controller instrumentation

After the signed-app trials the two read-only emulators were closed. A fresh Android 15 emulator booted with the original one-bond test configuration. It received only the controller instrumentation package (`b66482168faa`). The test creates its own temporary preference in that package. An unrelated advertiser stays on the private emulator radio to check filtering. The [repeat procedure](2027-01-01-dx180.md#repeating-the-virtual-test) describes the setup. These checks exercise the controller and Bluetooth callbacks. A matching advertisement alone is never an approval.

**Past the former timeout.** `saved-wait-late` reached the initial wait after 30.146 seconds. The alternative search took 10.026 seconds. The original wait lasted 59.942 seconds and the direct retry took 12.003 seconds. The controller rejected the expired alternative and kept the same pending player. A fresh search crossed 180 seconds. The request remained live at 182.051 seconds until the test simulated leaving the foreground. Neither advertiser received a connection. A seven-second follow-up confirmed that the old choices stayed gone. Reopening was still allowed until explicit Disconnect.

**Searching and switching.** Three more Android 15 controller checks passed. Each started with the same one bonded player unavailable.

| Case | Search | What happened |
| --- | --- | --- |
| `saved-wait` | 10.052 s | No match. The original wait lasted 60.104 s and the direct retry lasted 12.010 s. The unrelated advertiser received no connection. |
| `saved-wait-alternate` | 10.042 s | One alternative appeared. The original wait lasted 60.122 s and the direct retry lasted 12.009 s. Neither advertiser received a connection. |
| `saved-wait-switch` | 10.092 s | Explicit selection produced one connection to the chosen fixture and none to the other. Remote reported the missing Companion service in 2.688 s, rejected the reused choice and retained the previous saved identity. It granted no access and did not automatically switch back. |

The original virtual Remote APK and single bond passed readback before shutdown. After shutdown the sizes and modification times of all three base disk layers for each of the two virtual devices matched their pre-test records. The private radio and emulators exited.

## Windows build and checks

* Flutter 3.41.4, Dart 3.11.1 and JBR 21.0.7. `flutter analyze --no-pub` and `flutter test --no-pub` passed all 3,123 tests. The 130 focused phone checks overlap the full suite. The first focused run exposed two test platform reset issues. The corrected suite passed.
* Gradle ran the protocol (198), library cache (7), controller (42), host (337) and adapter (452) suites. All 1,036 passed. The BLE module has no separate JVM tests. All 317 overlapping release host tests passed separately. The controller instrumentation APK, reference Remote debug build, controller and BLE lint completed. An initial incremental Kotlin build could not resolve a helper. A build with `-Pkotlin.incremental=false` passed.
* Phone release lint finished with zero errors and six existing warnings after normalizing Windows drive paths in the ignored `local.properties`. The two initial `PropertyEscape` errors concerned local SDK paths. No machine-specific paths are part of the change.
* `scripts/test-swift-protocol.ps1` passed 130 Windows Swift protocol tests. Swift syntax parsing covered 28 files. This does not check iOS frameworks, signing, CoreBluetooth or physical behavior.
* `python -B -m unittest discover -s scripts/tests` passed 260 tests. The separate privacy, iPhone version and unplug handoff suites passed 4, 11 and 10 respectively. The 39 inventory checks include Android 13, 15 and 17 GATT formats, unrelated apps and unknown results. The reader also counted one corresponding link on each Android 15 guest. The 62 report tests include Android and iOS operation counts, repeated requests and comparisons across rolling exports.
* All 89 Python preparation checks from `apple-preparation.yml` passed on Windows with no skips. These overlap the version and handoff suites. The scripted simulator launch fixtures stub the Apple commands. They do not run Xcode.
* Android release `Remote-45-6a98cf57b8da.apk` is 56,628,395 bytes. SHA-256 `6a98cf57b8da741bcdd1380df999f9fa9840c6d50af38f6c1f1091970e04659b`. Package, original signer receipt, permissions and privacy checks passed. The default build omits the optional account callback. No APK or signer belongs in Git.

## Device checks planned at the end of the lab run

1. Keep the DX340 Companion installed and artwork sync paused. Before any approved phone update, compare the actual installed signer, package and permissions again. Preserve approvals, bonds, music, lyrics, backups and saved previews. No new permissions are needed for these changes.
2. On an approved test phone, leave Remote visible and the saved player unavailable for over five minutes. Bring only that player back. Check the same identity, one fresh authorization, no replay and no Connect tap. Repeat with Home, Cancel, an expired list and a second approved player. Keep each device and build separate.
3. Use the original street Bluetooth accessory for a separate test with the player asleep. Export reports around the output change. Distinguish a lost link from a live link with no active source. A battery-powered 30-minute hold, walking, bag, range, phone calls and cellular-off checks remain open.
4. On Mac check the [covered Open Playlists failure](2026-12-31-mac-approval.md#playlist-report) on the existing iPhone build first, with approval. Then verify the new phone code on iOS with Xcode and an approved physical phone. Watch build 16 was not changed. Do not infer iPhone, Watch or DX180 results from this lab.
