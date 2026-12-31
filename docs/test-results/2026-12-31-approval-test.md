# Test approval with a saved phone

31 December 2026, Windows, Hong Kong time. [User steps](../direct-approval.md#test-with-your-current-phone) · [Protocol](../../protocol/specification.md#offline-approval-test-dpt1) · [Previous enrollment and PIN verification](2026-12-30-direct-approval.md).

## Builds and preservation checks

The physical targets are the iBasso DX340 on Android 13 and Pixel 9a on Android 17, both on the original Android user. The release APK of the artwork-only snapshot 40 was never installed. The shared app in build 41 includes the intervening artwork changes. All checks here focus on approval. No new artwork scan or music playback was requested.

| Device | Installed baseline | Reviewed update | SHA-256 of reviewed APK |
| --- | --- | --- | --- |
| DX340 | Companion 0.1.0 debug, code 1 | Companion 0.1.0 debug, code 1 | `6c5a1a99d933e998cf5047d7a68c66befe572a8b360495ba9810d7a232070d80` |
| Pixel 9a | Remote 0.2.0 release, code 39 | Remote 0.2.0 release, code 41 | `c15dcd6bd6b4d9d46118ce638011e558344f1095ce20f6d936ad58e1d4b0befd` |

**Verified before installation.** Read back each installed package and compared it byte for byte to its archived APK. Checked the original signing certificate, package, launcher, versions, permissions and hardware requirements using apksigner and aapt2. Verified the release manifest privacy checks for both apps. The companion installed for local development remains debuggable. No production signing or publication is implied.

The baseline matched the previous owner setup. It included one certified approval, four legacy entries, a trusted computer, no request or waiting certificate, eight player bonds and one phone bond. Saved markers cover normalized controller records, install identity, permissions, Companion preferences and 2,529 stable files. Only size and modification time were checked for the protected owner PIN record. Remote showed 5,366 saved previews, two individual lyric saves and manual lyric search. Public Music contained 5,186 files, including 3,066 audio files and 2,081 LRC files. The inventory compares paths, sizes and modification times plus LRC contents and source app identities.

## Local verification

- **Verified** with the real Android phone protocol and player verifier in the same tests. A generated witness chain and fresh software keys exercise issuance, wrong code followed by correct code, loss of the first lease, a second signed challenge and cleanup. Rejections cover three errors, missing permission, reused permit, old app version, wrong player, changed trust or key, premature resume, replay, expiry, interrupted verification and attempts to use the test link for real commands.
- **Verified** 998 Android JVM cases across the protocol (196), phone controller (37), player (310), source adapters (448) and library cache (7). Android debug, release, test and supporting app builds and lint tasks passed. The player lint reports had 37 debug and 35 release warnings, with no errors.
- **Verified** 46 of the security and enrollment tests repeated on an isolated Android 15 runtime using the installed candidate Companion classes. The player approval file remained absent there. The emulator Bluetooth service stayed off after reboot. Those 46 tests use synthetic evidence and do not exercise a radio. Removed the disposable emulator after retaining the results.
- **Verified** Flutter analysis, all 2,866 Flutter tests, Android release build and release lint (five warnings, no errors). A small-screen test initially exposed scroll restoration hiding the result. The corrected screen uses distinct scroll positions for the test and its result. The focused suite passed all 24 connection tests.
- **Verified** 19 Python privacy, issuer, certificate and status tests, 30 Windows protocol tests and a draft 2020-12 schema check. The schema accepted 8 DPT1 shapes and rejected 58 invalid ones in addition to the earlier 9 positive and 10 negative cases.

Local logs, package digests and redacted observations live under `artifacts/rehearsal/`. Work ran in an isolated copy under `work/od` with the existing offline SDK and original development signer. No PIN, test digits or private signing key are needed to rerun the local tests.

```powershell
# android/
./gradlew.bat --offline --no-daemon --max-workers=2 :core-protocol:test :controller-core:testDebugUnitTest :library-cache:test :source-adapters:testDebugUnitTest :host-app:testDebugUnitTest :host-app:assembleDebug :host-app:assembleRelease :host-app:assembleDebugAndroidTest :remote-app:assembleDebug :ui-probe-app:assembleDebug :host-app:lintDebug :remote-app:lintDebug :ui-probe-app:lintDebug :controller-core:assembleDebugAndroidTest :host-app:lintRelease :controller-core:lintDebug :core-ble:lintDebug

# phone/
flutter analyze --no-pub
flutter test --no-pub --reporter expanded --concurrency 2 --timeout 5m
flutter build apk --release --no-pub

# phone/android/
./gradlew.bat --offline --no-daemon --max-workers=1 --no-build-cache :app:lintAnalyzeRelease --rerun :app:lintReportRelease --rerun :app:lintRelease
```

## Physical verification

**Verified the full test on the physical pair.** At 01:46:08 both devices had Bluetooth on, Wi-Fi and mobile data off, and no default route. The owner entered both numbers privately on the player and reported success on both screens. After the owner confirmed completion, a device-side filter returned only allowlisted status labels. At 01:47:35 both apps showed **Test passed**. Companion reported the temporary phone had reconnected and its approval had been removed. The player again showed **Remote connected** and the normal **Test phone approval** action. The saved controller digest still matched. At 01:47:36 both devices again showed Bluetooth on and no network route. These are before and after observations.

**Verified the fresh connection and cleanup.** At 01:48:32 the Pixel reported two successful HELLO and AUTHORIZE exchanges in the same app process. The first established the regular session. The second followed the test disconnect. Both returned a successful GET_STATE, including a new read after the second grant. The 14 test requests were recorded as OTHER. Status labels on both devices established success. A further cold restart at 01:48:49 reconnected offline with the saved approval. The 01:49:24 report showed one new HELLO, successful AUTHORIZE and applied GET_STATE. Both test reports passed the privacy check, contained zero playback actions and were removed after checking. The original Wi-Fi, mobile data and airplane settings were restored at 01:49:40 with Bluetooth on and active default routes on both devices.

**Final preservation checks.** After the owner test and cold restart the Pixel showed the same 5,366 previews, two individual lyric saves and manual lyric search. The 2,529 stable app-file markers, public Music inventory, LRC content hashes, source app identities, owner configuration presence, controller records, bond counts, app install identities and network settings matched.

**Restored DAP Apple Music browsing with the owner’s approval.** The DX340’s DAP Apple Music browsing accessibility service was still enabled in the 01:41 check after installation. The comparison at 01:50 found only DAP Mango browsing enabled. Android’s settings history places the update during the private step, when no device commands were running. The cause is unknown. No app code in the test writes that system setting. The owner requested restoration. In Android Settings → Accessibility, **DAP Apple Music browsing** was off and **DAP Mango browsing** was on. Enabled only **Use DAP Apple Music browsing**. Left both shortcuts unchanged. At 01:54:53 Android showed both services on and both bound. At 01:55:28 the original service names, permissions, controller digest and all other tracked markers matched exactly. The owner PIN was still provisioned. Both radios had their original settings, Companion showed **Remote connected** and Remote was back on **Player**. No source selection or audio test was performed.

### Setup and checks before the private step

**Verified installation.** At 01:36:48 Companion and at 01:37:20 Remote were verified after [in-place Android updates](https://developer.android.com/tools/adb#pm). Each installed APK matched the staged file byte for byte. After each update the normalized approvals, saved data markers, settings and Bluetooth bond counts matched the baseline. Both apps showed a live connection at 01:37:35 without new pairing, reapproval or a PIN entry. Companion offered **Test phone approval**. The owner record size and timestamp were unchanged.

The player and phone test screens use [Android’s secure window flag](https://developer.android.com/security/fraud-prevention/activities#flag_secure). Only the owner enters a PIN or test code on the physical DX340. No screen reading or input automation is used during the private steps.

**Verified offline denial and normal reconnection.** At 01:38:04 the devices had Wi-Fi and data off, Bluetooth on and no internet route. With no test window open on the DX340, the approved Pixel requested a test. Companion refused and Remote showed **Test closed** with the instruction to start on the player. Both remained connected. The PIN record’s modification time and the controller digest stayed unchanged. At 01:39:06 the separate **Check this phone** action verified the real Pixel hardware evidence over Bluetooth.

Remote’s first local connection report had HELLO and AUTHORIZE, two applied GET_STATE results and two OTHER requests. The journal intentionally groups the unarmed test and compatibility check under OTHER. Their outcomes came from the screens. After a full stop and restart of Remote, the Pixel reconnected at 01:40:02 with its saved approval and returned another applied GET_STATE result. Neither report contained playback writes, addresses, track titles, PINs, test codes, challenge or proof fields. Removed only the two reports generated for the check after saving the summaries. Restored both devices’ original Wi-Fi, data and airplane settings with Bluetooth on and active default networks at 01:40:54.

**Verified after restart.** All 5,366 saved previews, both individual lyric saves, the manual search setting, approval records and earlier data markers matched. The public Music inventory and LRC content hashes matched the pre-update checks. Apple Music 7.1.0 showed **Downloads → SD Card** in its own settings at 01:43:13. Mango Player 4.1.37 and Apple Music still matched their source app identities. These comparisons do not verify the bytes or playability of every audio file or private Apple Music download. The phone’s release build exposes counts and a working saved connection. Its private app files were left in place.

### Scope

A deliberately incorrect code was rejected in the isolated software tests. The owner’s physical run did not report a wrong code. This exercise retained the Pixel’s original bond and signed outer connection. It does not establish first-time operating-system pairing with a second physical phone, permanent direct enrollment on separate hardware, or audio playback.
