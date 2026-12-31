# Offline app authentication

This report covers the first signed-request implementation. [Offline installation certificates](2026-12-30-installation-certificates.md) and [direct Android verification](2026-12-30-direct-approval.md) added separate checks for the installation during setup. The [physical approval rehearsal](2026-12-31-approval-test.md) records what was tested on the Pixel and DX340.

30 December 2026 · Windows · local work based on `fdeae6486761`. See the [owner guide](../privacy-and-security.md), [wire protocol](../../protocol/specification.md#mandatory-offline-app-authentication-das1) and [previous privacy review](2026-12-30-privacy.md).

## What the player accepts

Companion requires both an authenticated Bluetooth pairing and the installation key the owner approved for that player. The first connection uses a separate eight-digit comparison in Companion. The player then checks signatures on authorization, reads and controls against a new challenge for each connection. A changed key cannot replace the approved key through a remote command. A controller saved by address alone has to complete setup once. Update both ends together.

The owner must start with a trusted copy of Remote. Enrollment establishes trust in that installation's key. It provides no independent certification of the app publisher. There is no account, online attestation, bundled signing secret or unsigned fallback. Replies and player identification still rely on Bluetooth. A compromised device or an unlocked approved Remote remains a risk. Revocation cannot recall data already sent. These controls apply to Companion's BLE service.

## Android emulator observations

Two isolated x86-64 Android 15 virtual devices, API 35, Android Emulator 36.1.9 on Windows. One ran Companion 0.1.0 (1) debug and the other ran the Flutter Remote 0.2.0 (36) development-signed release build. Bluetooth was on, airplane mode was enabled, Wi-Fi was off and Android reported no active default network on either device. The tests used the Android Bluetooth stack and the emulator's simulated radio. No owner device, real library or music service took part.

| Check | Evidence and result |
| --- | --- |
| **Verified** · OS pairing and enrollment | Matched the system pairing numbers and left optional contacts and call access off. A pending request expired without a grant. Remote displayed a separate eight-digit value. An incorrect value failed. A matching value enabled authorization. Three mismatches closed a new setup window without saving a controller. |
| **Verified** · Authorized requests | Companion recorded an encrypted subscription, local approval and one authorized controller. Remote received a state reply on refresh. The source correctly reported no supported music app. A report exported on this synthetic phone included successful HELLO, AUTHORIZE and GET_STATE results. A check of that export found no comparison code, app key, challenge, signature, fingerprint or private key fields. |
| **Verified** · Restart | After successful enrollment the two app processes were stopped and reopened separately. The approved key reconnected without an additional code. The standalone Android Keystore fixture verified a fresh signed request after process death and after a virtual device reboot. It checked that the private key returned no encoding, a second player got a different key, a repeated packet failed and both ends derived the same comparison digits. |
| **Verified** · Upgrade and reinstall | An earlier local pre-authentication Remote with the same package, build number and signer was refused with `APP_AUTH_REQUIRED`. In-place restoration of the authenticated app reused its approval. An emulator-only uninstall and reinstall retained the Bluetooth bond but produced a different key and `APP_KEY_CHANGED`. Removing the original approval on Companion and completing fresh setup restored access. No personal app was removed. |
| **Verified** · Second app on the same bonded phone | Built the native reference in a disposable copy under a distinct application ID. Verified matching development signing certificates and different installed Android UIDs. With Flutter Remote previously approved and then closed, the second app reached an encrypted subscription and was refused with `APP_KEY_CHANGED`. No new approval was offered. The original Flutter installation then reconnected automatically with its existing key. |
| **Failed, corrected and verified** · Revocation | The first build removed authorization, but the phone could still display “Player connected” until a refresh failed. Companion now drops the grant and unsent replies before a best-effort, content-free access-ended indication. The first UI check 2.2 seconds after **Remove access** showed the removal message without refreshing. After restarting both apps, Companion still showed zero approvals, the bond remained and manual reconnect failed. **Remove all** also ended the live session. |
| **Verified** · Isolated approval storage | A temporary preferences file exercised migration, a changed pin, controller capacity, unknown bonds, one removal leaving seven records on disk, removal of all grants and unrelated preference preservation. Simulated commit failures were detected for single, all and stale-bond removals. The probe checked the real approval map was unchanged and deleted the temporary file. Actual disk exhaustion and the stop-service warning were not induced. |
| **Test environment issues** | Some virtual boots failed at Bluetooth stack startup, ran on separate simulated radios or left a one-sided virtual pairing. Sequential cold starts followed by re-pairing only the disposable profiles restored the test. Resuming an uninitialized key fixture failed as expected. Creating it first on that profile and resuming after a process stop passed. No physical-device conclusion follows from these recoveries. |

**Verified on the final emulator builds.** Compared installed base APK SHA-256 hashes with both final packages below. With both OS bonds present and no approvals, an incorrect code kept the request pending, and the correct code then connected. Refreshed state, closed Remote, repeated the separate UID test and confirmed the same refusal and automatic return of the approved installation. Per-controller removal cleared the connected indicator and displayed the access-ended message at the first check, 2.2 seconds later. After both apps were force-stopped and reopened, both system bonds remained, Companion listed zero grants and Remote showed **Verify Remote once** with local setup instructions. Repeating setup restored authorization.

**Verified offline recovery.** With the final builds approved again, switched Bluetooth off and back on in the virtual player. The recorded sequence included a new connection, encrypted subscription and fresh authorization without another setup code. Stopping both app processes and cold-launching them also restored access with no prompt. Both devices still reported no active default network. At the end of the run the two disposable Android profiles and their temporary keys were removed. No hardware installation, radio setting, publication or signing identity was changed on an owner's device.

## Build and regression checks

| Check | Result |
| --- | --- |
| **Verified** · Android | 947 JVM tests passed with no skips. Protocol 190, controller 31, library 7, sources 448 and host 271. The signed-message tests cover exact bytes, reconnect, sequence handling, changed keys, stale epochs and unauthorized access to cached replies. The queue test drops unsent fragments for a revoked peer and preserves a second reader. Debug, release and instrumentation targets built. |
| **Verified** · Android lint and privacy | Zero lint errors. Warnings were 37 for Companion debug, 35 for Companion release, 6 for native Remote, 1 for the UI probe and 5 for Flutter Remote release. BLE and controller modules had no reported issues. The packaged manifest checks for both apps, Remote v2 APK signature verification and all three Python privacy tests passed. |
| **Verified** · Flutter | Locked offline dependencies, clean analysis and 2,553 tests passed on the final isolated build. The main checkout also passed analysis and all 44 connection, reconnection and search-privacy tests after the new guidance. An earlier main checkout suite passed 2,579 tests before the final reminder change. Initial setup widget tests needed platform override cleanup. These counts overlap and should not be combined. |
| **Verified with limits** · Swift | Swift 6.4.4 parsed 28 files and ran 121 portable tests on Windows. A public fixture checks the comparison digits, signed bytes and framing across Kotlin and Swift. Windows uses the fixture digest and signature, and Java verifies the signature. The conditional CryptoKit test, Apple SDK build, device signing and Secure Enclave behavior still require Apple platforms. |

## Reproducing the local checks

Windows used JDK 21, the Android SDK and Gradle 8.14. The isolated phone snapshot in `work/auth30` kept the same Remote 36 artwork files through all emulator passes. Subsequent unrelated library and artwork changes in the main checkout are outside that APK. All authentication sources in the final phone snapshot match the working tree. No signing key was copied into the repository. Logs, emulator-only captures and APK hashes are under the ignored `artifacts/app-auth/` directory.

From the repository root with the SDK configured, the main checks used these commands. For an isolated phone build, run the phone commands in the corresponding copy alongside its matching Android modules. Remote uses the existing external development signing identity. Do not ship this development APK or install the unsigned Companion.

```powershell
Push-Location android
./gradlew.bat --offline --max-workers=3 --no-daemon :core-protocol:test :controller-core:testDebugUnitTest :library-cache:test :source-adapters:testDebugUnitTest :host-app:testDebugUnitTest :host-app:assembleDebug :host-app:assembleRelease :host-app:assembleDebugAndroidTest :remote-app:assembleDebug :ui-probe-app:assembleDebug :host-app:lintDebug :remote-app:lintDebug :ui-probe-app:lintDebug :controller-core:assembleDebugAndroidTest :host-app:lintRelease :controller-core:lintDebug :core-ble:lintDebug
Pop-Location
Push-Location phone
flutter pub get --offline --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub --reporter expanded --concurrency 3 --timeout 5m
flutter build apk --release --no-pub
Push-Location android
./gradlew.bat --offline --max-workers=3 :app:lintRelease
Pop-Location
Pop-Location
./scripts/test-swift-protocol.ps1 -SwiftCompiler $swift -Runtime ./work/swift-local/Runtime -ZlibRoot "$HOME/anaconda3/Library"
python scripts/test_mobile_privacy.py
python scripts/check_android_privacy.py artifacts/app-auth/companion.xml artifacts/app-auth/phone.xml
git -c core.safecrlf=false diff --check
```

The manifest inputs were generated with `apkanalyzer manifest print` on each corresponding APK. The local Windows Swift command used the installed Swift compiler path in `$swift`. The schema check used Draft 2020-12 against the [request schema](../../protocol/schemas/request.schema.json), with two accepted and six rejected cases.

For a disposable Android emulator only, install the isolated controller test APK and the matching Companion debug and instrumentation APKs. Specify the particular virtual device serial for every command. The controller fixture tests only its own app-private test keys. Run the Companion fixture before enrollment because instrumentation can restart the target app.

```powershell
$package = 'org.dx340.remote.controller.core.test'
$runner = "$package/org.dx340.remote.controller.ControllerIdentityCheck"
adb -s $testPhone shell am instrument -w -e mode create $runner
adb -s $testPhone shell am force-stop $package
adb -s $testPhone shell am instrument -w -e mode resume $runner
adb -s $testPlayer shell am instrument -w -e mode controller-approvals org.dx340.remote.host.test/org.dx340.remote.host.SourceProbeInstrumentation
```

For the second installation, the disposable native build used `org.dx340.remote.controller.verification` and a separate label. The reference source in the repository still has its original application ID. Installing that unmodified reference alongside Flutter would target the same package. Check each ID with `aapt2 dump packagename`, compare the signing certificate with `apksigner verify --print-certs` and confirm different UIDs via `pm list packages -U`. Close the approved app, use **Setup → Find a player** in the second installation and select the same already bonded player. No pairing window is needed. Check for key-change refusal on both sides, close the second app and relaunch the first.

## Build identities

Copies of the three final Android outputs and a checked `SHA256SUMS.txt` are in `artifacts/app-auth/verified-builds/` on this PC. These are development artifacts. The unsigned Companion is for inspection, and the debug Companion was used only on the emulator.

| Android output | SHA-256 |
| --- | --- |
| Final Companion debug for the emulator | `1e651322267821ad00c74a8d35ff8159778235495323f66bb34b62e15f36d73b` |
| Final Companion release, unsigned | `eb34fd2744d64011d64b7c8e063ebc143131f125e6dd99e63665dbbe3fd65503` |
| Final Flutter Remote, development signed | `b1f11896861048a3e28c35bb7841db69a4925c4b5042f06644c9be0d10bb1ab2` |
| Temporary second app used for the independent UID test | `cc4e20168f52978402200d4032f4e3e55315b0e7f8ef1631479410ed21400af2` |
| Earlier pre-authentication Remote used for compatibility | `3ecd6dd083c16fd74dcf2d87582e5f9a4b8c2b937a976012fc9328959cd54cff` |

The initial pairing, upgrade, reinstall, report and stale revocation UI observations used Companion debug `5a2b186e9b37…` and Remote `4b074d7f766f…`. The corrected notice, three mismatches, second app and revoke-all observations used Companion debug `4a41919dcb39…` and Remote `ec4e98f57ffd…`. The final builds add a persistent setup reminder for the saved player on receipt of a valid access-ended notice and handle loss of Bluetooth permission at notice time.

## Physical acceptance still needed

1. **Blocked on a coordinated upgrade.** Preserve the ongoing artwork work and the existing keys, app data and OS bonds. Confirm package IDs, signer matches, installed versions and current artwork checkpoint before updating either physical device. Never uninstall to solve a signing mismatch. Use matched non-debuggable builds for normal use.
2. **Not tested on DX340 or Pixel.** With owner authorization for the device changes, disconnect the remotes, take both offline with Bluetooth enabled, update both ends and confirm address-only approval cannot read state. Open Companion setup for one minute. Check the system prompts and enter the eight digits shown by the intended installation. Confirm ordinary reconnect after app restart, player sleep, Bluetooth loss and a device reboot. Check both screens for the current source, expected track, playback state and advancing position.
3. **Not tested on Apple hardware.** On a Mac run `swift test --package-path apple`, then use the [iPhone build procedure](../iphone-without-app-store.md) and [Watch build procedure](../apple-watch.md#developer-setup-on-mac). Verify signed builds on a physical iPhone and Watch. Check setup independently, key persistence after first unlock, CoreBluetooth restoration, reconnect and the signed Watch sleep and wake flow alongside the phone. A simulator cannot establish Secure Enclave behavior.
4. **Not tested on multiple physical controllers.** With dedicated test approvals, revoke one during a read while a second approved remote stays connected. Check the other remote still gets state, no new commands execute from the removed app, stale callbacks are ignored and the source keeps playing. Recheck after process death. Preserve retained owner approvals.
5. **Not tested here.** Offline browsing or playback in Mango Player and Apple Music, Apple Music download integrity and SD Card destination, headphone audibility, audio quality and background battery cost. This work changed no source adapter, media file or download setting.
