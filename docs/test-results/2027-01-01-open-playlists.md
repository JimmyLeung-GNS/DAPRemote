# Apple Music · Open Playlists from a covered list

1 January 2027 · Windows · Hong Kong time · [Mac observation](2026-12-31-mac-approval.md#playlist-report) · [Pixel baseline](2026-12-31-remote42-artwork.md)

**[Open Playlists passed on the Pixel](#physical-pixel-check). The covered iPhone case remains open.** The updated Companion returned eight downloaded playlist rows in 4.541 seconds on the DX340 using the ordinary deadline. In a separate simulated return, the previous Companion stopped after three Back actions and the new Companion returned a nonempty list in 13.509 seconds with the longer reply window. The original iPhone request flags and the exact cause of that failure are unknown.

## What changed

The owner saw **Tap Library to reopen Apple Music** on the already active Library tab of Recover.Me 43. Companion recorded Back at 4,863, 6,204 and 7,202 ms, a 574 ms last screen read and no list frame. That left 698 ms under the normal 7,900 ms limit. A further 205 ms between samples and another 574 ms read would already cross it. The previous implementation only allowed extra time after a confirmed Library grid scroll, which can occur later than the panel return.

* The Kotlin and Swift clients already use `appleGridReturn` for an approved, ready Apple Music section with assisted wake and the advertised capability. It requires page zero with no parent or revision. The BLE reply window stays at 20 seconds for this request and 12 seconds for ordinary browsing. The phone's artwork sync flag is independent. See [section timing](../../protocol/specification.md).
* Companion starts with the same 7,900 ms, or 9,000 ms for the existing cold return. After two successful, ordered panel Back actions on a negotiated request, navigation may use up to **14,000 ms from the original start**. Each requires two focused matching samples. The second needs a different allowed page on the same track, panel and window. The first grid scroll cannot reduce the ceiling. No timer is restarted.
* The initial 21 root reads still gain one per distinct grid scroll. Confirmed panel progress also permits two samples per successful Back and four for the Downloaded shortcut and root. Four Back actions allow 33 root reads before any scroll. An unchanged screen cannot earn those reads or repeat a Back. Lease, dialog, focus, window, track, live controls and elapsed time are checked again as navigation proceeds.
* Returning from a known playlist to Playlists requires stable, nonempty browsable rows. An empty header cannot finish this return. A different live category label cannot receive the click. Long returns skip new cover capture at 12,200 ms with negotiation or 4,200 ms otherwise. The 6,000 ms gap between the maximum navigation and reply limits must also accommodate wake and delivery. It is not a measured Bluetooth transfer time.
* In the shared Flutter Library, generic reopen and timeout messages now name the **Open Playlists** button or the current section. Specific source prompts still take precedence. The message never starts a read, resumes a scan or selects a song.

## Simulation

The Windows JVM replay called the compiled service's `browse` entry point through `browseInternal` against reduced synthetic Apple Music 7.1 layouts. It used a simulated clock, Android accessibility nodes, callbacks, focus and media session. It used the real parser, navigation, row parsing and response construction. It supplied no artwork cache and rejected attempts to read hidden lyric words. The harness and logs are local under `work/jan01-open-playlists/` and `artifacts/jan01-open-playlists/`. The portable regression tests are in `AppleBrowseNavigationTest`, `ApplePlayerPanelTest` and `artwork_sync_test.dart`.

The first six synthetic read costs were 2,250, 2,408, 465, 466, 294 and 294 ms with the service's 205 ms delays. These reproduce the three recorded timestamps. The individual costs, fourth Back and all later events are modeled. The principal case uses 574 ms per subsequent read.

| Case | Result |
| --- | --- |
| Checkpoint, with and without negotiation | Both stopped with `UI_SETUP_REQUIRED` after Back 3. Neither returned a frame. |
| New ordinary request | Stopped at the first read past the 7,900 ms deadline, at 7,981 ms. No fourth Back. |
| New negotiated request | Back 4 at 8,760 ms, Downloaded at 10,363, Playlists at 12,011 and one browsable, nonplayable row at 13,509. Used 12 of 33 root reads. |
| Phone supplying the maximum 96 synthetic cover hints | Eight browsable folders at 13,509 ms. Zero new preview crops or thumbnail references. |
| Temporary empty heading | Waited for actual rows and returned at 13,741 ms. |
| Grid after the panel | First scroll at 9,835 ms, rows at 13,145 ms. A stuck grid received one scroll. |
| Stalled screen and slow rows | One Back on a stationary panel. The fast stationary case hit 21 reads. A row read ending at 14,261 ms was rejected. |

An additional simulation exposed a focus change during the final live window lookup. The earlier implementation still attempted Back in that case. Companion now rechecks the track and focus after the lookup, and validates the request both before and after it. Loss of negotiated wake permission also stops the operation. The regression test covers seven outcomes including an unchanged window and a missing window.

All 30 final scenarios met their assertions. Six reached rows and 24 stopped as intended, including changed track, window, focus, revoked authorization, lost or changed labels, rejected actions and source dialogs. These cases exercise browsing locally. They cannot establish which flags the iPhone actually sent, whether the player returns the same layout or whether the BLE reply arrives.

The Android and iOS widget tests also delivered a delayed reply without thumbnails. A saved playlist retained its matching picture after moving to a different row. An unfamiliar playlist in the old position stayed blank. There was one normal browse and no Sync request. The test originally expected a full digest in the outgoing hints. The wire format uses 16 hexadecimal characters. Correcting the assertion required no change to cover matching or transport. This test does not establish the number of missing pictures on any device.

## Windows checks

The initial worktree was clean. After fetch, checkpoint and main both pointed to `a946c2ba91046363a37ecab270ab65ffa9d90a87`. The three GitHub workflows succeeded on each branch for that SHA. Those six runs cover the incoming commit only.

Flutter 3.41.4, Dart 3.11.1, Java 21.0.7, Android SDK 36, build tools 36.1.0, platform tools 36.0.0 and ADB 1.0.41 were available. The offline dependency cache lacked a pinned package. `flutter pub get --enforce-lockfile` obtained it on Windows without changing the lockfile.

| Check | Result |
| --- | --- |
| Android unit tests and build | 1,033 passed, zero skipped. Core protocol 197, library cache 7, controller 40, source adapters 452, host debug 337. BLE reported no unit test sources. Separately, 317 overlapping host release tests passed. Debug Companion and release vital lint passed. |
| Flutter | Analysis and formatting passed. All 3,074 tests passed, including Android and iOS widget variants with one normal browse, 14 seconds of simulated delay and the original paused bookmark. |
| Swift 6.4.4 on Windows | Eight selected `FramingTests` passed, including all 37 shared reply fixtures, 16 of them BROWSE. No Apple SDK or CoreBluetooth execution. |
| Android phone | Release APK built. Release lint initially found two errors on the disabled login callback's browser filter. The offline manifest now omits the callback. A configured manifest includes the exact return link. Final lint passed with six resource and Kotlin suggestions. |
| Privacy | Four Python checks and both merged release manifest checks passed. Seven synthetic Gradle manifest merges produced one callback with all four public inputs and none for each missing input, an empty input or the default configuration. No account was used. |

From `android/`, run the following with the scoped local signing environment already configured. Keep signing material outside the checkout.

```powershell
.\gradlew.bat --offline --max-workers=4 --console=plain :core-protocol:test :library-cache:test :core-ble:testDebugUnitTest :controller-core:testDebugUnitTest :source-adapters:testDebugUnitTest :host-app:testDebugUnitTest :host-app:assembleDebug :host-app:lintVitalRelease :host-app:testReleaseUnitTest
```

From `phone/` with the pinned Flutter SDK and locked dependencies ready, run

```powershell
dart format --output=none --set-exit-if-changed lib/main.dart test/artwork_sync_test.dart
flutter analyze --no-pub
flutter test --no-pub --concurrency=4 --reporter expanded
flutter build apk --release --no-pub
.\android\gradlew.bat -p android --offline :app:lintRelease
```

From the checkout root, run

```powershell
python -B -m unittest discover -s scripts -p test_mobile_privacy.py
python -B scripts/check_android_privacy.py android/host-app/build/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml phone/build/app/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml
```

| Windows build | APK SHA-256 |
| --- | --- |
| Companion 0.1.0 (1) debug | `4491bc7adfab3cf5ed66a4db465c25f20b814097dbb2c06cc7fbb420cc4ef0f8` |
| Remote 0.2.0 (43) Android release | `0463b399a4c187e0896f75b4de82f2098448cb9fc8c023a6d59b8f85abae0ce5` |

Both candidates matched their respective archived installed signer records. Companion has no Internet permission. An older local Companion output had a different signer and remains separate. The phone APK matched Remote 42's signer and permissions and passed the compiled manifest privacy check. Verify the live package before any authorized replacement. Do not infer installation from the build number.

The archived Remote 42 source already requests `appleGridReturn` under the same conditions. Its APK matched the [previous installed hash](2026-12-31-remote42-artwork.md#update-and-preservation). The physical check confirmed negotiation on 42. The new Flutter wording remains untested on devices.

## Physical Pixel check

**Verified · 05:15–05:21 HKT.** The owner authorized a Companion-only update and one Pixel check. The DX340 ran Android 13 with Apple Music 7.1.0 (1635). The Pixel 9a ran Android 17 with Remote 0.2.0 (42). Both devices had Bluetooth and Wi-Fi enabled. Control used the encrypted Bluetooth connection. No network settings changed. This run checked the Downloaded section without establishing strict internet isolation.

### In-place update

1. Pulled the installed Companion APK and verified its SHA-256 as `30d5ddbebc0cb864922e5045182698c68b863d37e3cb35e9439fb55c4e8290c0`. With build tools 36.1.0, `apksigner verify --print-certs` found the same single signer on the installed and candidate APKs, matching the original signer record. The package, declared permissions and normalized compiled manifests matched. Both builds use version 0.1.0 (1).
2. At 05:15:27, a single DX340-targeted `adb install -r --no-incremental` succeeded. The installed APK hash matched the complete `4491bc7adfab` build hash above. The Pixel APK SHA-256 stayed `497f07ee45ee09fa35b14ae3ab5deebfff6750ac94c3ef40c7f78a499ab6bee2`. No phone, Watch or source app was updated.
3. Before and after replacement, all five approvals, nine Bluetooth bonds, app permissions, owner PIN state, control and library preferences, app identity, original install time and mounted storage matched. The listener and phone control services recovered. At 05:16:30 the Pixel used **Connect to DX340** once after showing an interrupted connection. Companion recorded an encrypted subscription and one connected approved controller. No pairing or approval was needed. Automatic phone reconnection remains unproven by this run.

### One Open Playlists request

At 05:17:27, with Library and Apple Music already selected, the Pixel tapped **Open Playlists** once. The existing request's Companion counters and the Remote screen were checked separately. No second browse, scroll or playlist selection was issued.

| Observation | Result |
| --- | --- |
| Navigation | `gridReturn=true`, `limitMs=7900`, `panelSteps=0`. Two ordinary Back actions at 727 and 1,945 ms. Section at 3,100 ms and rows at 3,994 ms. Used 8 of 21 root reads. |
| Companion result | `elapsedMs=4541`, `stop=rows`, frame available and no longer busy. Downloaded context, page zero, eight rows with more available. Five inline previews and five references. This measures work on the player only. |
| Pixel result | The 7.7-second sample did not yet show Playlists selected. The 18.7-second sample showed it selected and populated. The exact time to display was not measured. At 05:21 the five fully visible rows and one partially visible row were still enabled. All six labels matched the first six entries of the saved 108-playlist catalog in order. The other two returned rows were outside the visible check. |
| Artwork | No Sync or Resume action. The Pixel offered **Sync all artwork** with no active scan. The prior totals stayed at 13,044 checked, 1,636 missing and five playlists skipped before, after and at follow-up. Inline previews came from the single browse. No new coverage claim. |

Sanitized counters and verification results remain local under `artifacts/jan01-open-playlists/physical/`. No playlist titles, Bluetooth addresses or signing material are included in the report.

### Still unverified

The Pixel negotiated the capability but never encountered the expanded player or lyrics panel. It did not exercise the new 14-second allowance. A separately authorized physical Recover.Me 43 check should record the starting screen, actual negotiation, ordered panel steps, deadline and nonempty phone rows from the same request. Do not infer iPhone success from this Pixel check or the simulation. The last Mac record for LyricsLive 43 and Series 8 Remote and launcher 16 is unchanged.

No automatic Apple Music reads, playback, volume tests, online lyrics, Watch lyrics work or uploads. Preserve permissions, Mango, SD Card downloads, local lyrics, backups, the Windows issuer and saved relay. Optional sign-in remains local development only.
