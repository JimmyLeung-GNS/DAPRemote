# Offline installation certificates and eight-digit approval

30 December 2026 · Windows · local development. See [owner setup](../offline-installation-certificates.md), [wire format](../../protocol/specification.md#offline-installation-certificates-dic1) and the [preceding signed-request tests](2026-12-30-app-authentication.md).

**Physical follow-up, 21:33 HKT.** The [DX340 and Pixel 9a test](2026-12-30-physical-installation-certificates.md) supersedes the device checklist below for this pair. The lab Companion APK uses a different signing identity. Use the tested original-signer Companion with both reconnect corrections. Preserve the existing issuer, approvals, Android package data and artwork checkpoint.

## Trust decision

Companion on the player pins a public authority only after the owner independently enters the computer ID from the offline signing tool. A bonded device with an installation key and a valid signed request can ask for a certificate during a locally opened setup window. The player persists one request, releases the setup window and exposes no music or controls. No BLE method can trust an issuer, import a leaf, enter digits, discard a request or revoke a grant.

The trusted computer verifies the request proof and checks the installation ID read from the trusted app before unlocking its issuer key. The owner imports the leaf on the player. Import consumes the pending request and leaves an unapproved installation. A **new** signed Bluetooth session using the certified key is required before Companion will check the eight digits. Removing access deletes the grant and certificate. Expiry stops authorization, including when certificate verification has been cached. Each reconnect still requires a fresh signed proof. There is no fallback to legacy trust.

The issuer is an owner-controlled endorsement of a key. Publisher identity and device integrity are **not independently attested**. An operator who trusts a counterfeit build can certify it. Keep issuer credentials private, protect the player’s local settings, keep clocks accurate and revoke lost devices locally. There is no network revocation service. Android uses [a local PKIX trust anchor](https://developer.android.com/reference/java/security/cert/PKIXParameters) with the direct issuer and an extension allowlist. The system file picker requests [local documents](https://developer.android.com/reference/android/content/Intent#EXTRA_LOCAL_ONLY). Use internal storage and USB.

## Local checks

- **Verified** on Python 3.11.5 with cryptography 44.0.1. Six issuer tests and three mobile privacy policy checks passed. The CLI test prevents socket creation. It covers wrong operator ID before unlock, malformed and mixed requests, key and certificate mismatch, existing files, hidden passphrase input, validity limits and independent verification of the public fixture. The local issuer ZIP passed its six tests from a clean extraction.
- **Verified** request schema. A DIC1 greeting, signed body fixture and certificate request body were accepted. Thirteen incompatible or incomplete bodies were refused. The schema checks structure. The application verifies signatures and active trust separately.
- **Verified** on Windows Swift 6.4.4. All 29 Swift sources parsed. The portable protocol suite passed 123 tests. On Windows the certificate fixture checks exact signed bytes, ID formatting, strict Boolean negotiation and signature bounds. The CryptoKit signature assertion is conditional on Apple SDK availability.
- **Development findings.** The first full phone run on the earlier snapshot passed 2,579 tests and failed two. The longer setup copy displaced a saved-lyrics action on iPhone and the Connect action at large Android text sizes. Shortening the first screen fixed both, verified in seven focused cases including a 320-pixel-wide layout at double text size. A clean Android build after the dialog refactor caught an unqualified autofill constant. The corrected code uses `View.IMPORTANT_FOR_AUTOFILL_NO`.

- **Verified** for Android. The final Gradle run completed all 449 tasks, including assemblies, unit tests and lint. The 959 JVM tests passed with no skips. That includes 194 protocol, 279 Companion, 31 controller, 448 adapter and 7 library tests. Tests cover proof, issuer and key mismatch, replay, stale files, clock bounds, interrupted writes, grant removal, unapproved reads, cached replies and diagnostic redaction. Lint had zero errors. Companion debug and release reported 37 and 35 warnings, Remote reference 6, UI probe 1 and Flutter Android release 5. The BLE and controller libraries had no lint findings.
- **Verified** for release packaging. Both decoded Android manifests passed `scripts/check_android_privacy.py`. Companion has no internet permission. Neither release APK contained an issuer key file or the public test fixture. Android's APK verifier accepted the development signature of the shared phone APK. The Companion release artifact is unsigned. The debug app includes a public synthetic test fixture and starts without a trusted issuer.

- **Verified** on the final shared phone snapshot. Flutter analysis found no issues. All 2,643 tests passed, including both earlier layout failures. The earlier full run used the Remote 36 source baseline. The final build includes the Remote 37 artwork changes. A byte comparison after the run matched 561 source and fixture files to the checkout. `git -c core.safecrlf=false diff --check` passed.

## Offline Android 15 emulator results

Two isolated x86_64 Android 15 API 35 emulators ran the actual Companion debug and Flutter Remote development-signed release packages. An additional client used the native reference source under a separate package and Android UID. Each installed app’s SHA-256 matched the candidate. Airplane mode was enabled, Wi-Fi and cellular data disabled, Bluetooth on, and the active default network reported as none. ADB operated only on these test emulators during enrollment. It copied the same public files that an owner would transfer over USB. The Android system picker performed all app file operations. The disposable issuer signed through the Python issuer library with its private key held in RAM. The encrypted key-file and terminal workflow were tested separately.

| Outcome | Evidence |
| --- | --- |
| Verified · persistence | Android Keystore instrumentation created and restored the same installation key across test processes. The Companion storage probe validated the public fixture on Android, required separate approval, rejected a ninth identity, preserved other records on removal and cleaned up its isolated preferences. |
| Verified · initial trust | Without an authority, no phone setup button was offered. The wrong computer ID was refused. The correct independently supplied ID enabled setup. The OS pairing numbers matched and optional contact sharing was off. |
| Verified · request and import | A protected link produced a 32-character installation ID and a request with exactly five public fields. Companion showed no code prompt yet. The request survived a cold launch. A wrong installation ID was refused at signing. The player rejected the root file in the leaf picker and kept the request. It accepted the matching certificate and still withheld control. |
| Verified · separate code | Three incorrect codes closed setup. The accepted certificate remained. A new signed connection and correct code produced a controller lease. Both screens showed connected and a signed `GET_STATE` completed. The exported phone report excluded the actual installation and computer IDs, key, authority digest, proof, challenge and code field. |
| Verified · same paired phone | The reference client under a different UID reached the encrypted subscription on the same bonded phone. Companion returned `APP_KEY_CHANGED` without opening approval or granting a lease. The original client reconnected afterward. |
| Verified · offline return | Both apps were force-stopped and reopened. They reconnected automatically. After switching Bluetooth off and on at the virtual phone, it connected again without a new issuer operation or code. |
| Verified · revocation and renewal | Active revocation ended access on both screens and survived cold starts. A closed-window reconnect was refused. A new request for the identical key and issuer had a different challenge and proof. The old leaf was rejected. Reopening the ID preserved the new request. A fresh leaf survived a restart but required another eight-digit approval to restore access. |
| Verified · reset and reinstall | The computer could not be forgotten while connected or after stopping with a saved controller. Removing all and confirming forget required trust again at restart. Fresh virtual app data produced a different installation ID. The old installation’s certificate was rejected. Discarding the pending request left no access across a restart. |
| Recovered · virtual Bluetooth | An initial emulator Bluetooth driver startup failed before installation. Restarting the virtual phone restored it. On the first pairing, the protected subscription returned status 1 once. A manual Connect retry with the existing bond completed enrollment. In a later test after forgetting both virtual bonds, one attempt produced no matching prompts. A virtual radio cycle restored discovery and a fresh pairing then reached the certificate step directly. Neither failed attempt granted access. Physical first-attempt reliability remains unknown. |

The emulators had no supported music source. No audio or library playback claim follows from these checks. Both virtual profiles, their test transfer files and scratch ADB keys were removed after testing. The temporary signing process exited. The redacted test record is under `artifacts/certificates/emulator-evidence.txt`. No personal issuer was generated.

## Build identities

These files were preserved locally in `artifacts/certificates/verified-builds/` with a SHA-256 manifest. The phone uses the Remote 37 source baseline plus this authentication work. The version number alone does not distinguish it from a separate artwork-only build.

| Artifact | SHA-256 |
| --- | --- |
| Companion 0.1.0 debug | `f5e0d3cb6b13a761ace1763de3891e853ac9dc90abbed97142d4c8d0fb5c548d` |
| Companion 0.1.0 unsigned release | `3137057082d1a8f225e21bbcb32a627a1986e477a5c828a0f5fa2310ab9bea32` |
| Shared Remote 0.2.0+37 development-signed release | `1520c5fc64fafd7de57e749a15a9ccb0987d9d3f0a904ca8c0f11558e705d10a` |
| Isolated reference client `org.dx340.remote.certificateprobe` | `2e0735e183ee26e0633712f3e7d4fe7ce7901a50180271da8b70be4700b2fb93` |

## Reproduction

Use the repo’s Android SDK, JDK 21, Gradle wrapper and pinned Flutter toolchain. The isolated working copy under `work/ic` includes the current Android and phone sources, protocol fixtures and schemas. The Windows test used a local Gradle cache and a keystore path supplied by the development environment. An issuer key and a development APK signing key are separate credentials. No signing material belongs in the repo.

```powershell
python -m unittest -v scripts.test_installation_certificates scripts.test_mobile_privacy
$swift = './work/swift-local/Developer/Toolchains/6.4.4+NoAsserts/usr/bin/swiftc.exe'
./scripts/test-swift-protocol.ps1 -SwiftCompiler $swift -Runtime ./work/swift-local/Runtime -ZlibRoot "$HOME/anaconda3/Library"
Set-Location android
./gradlew.bat --offline --no-daemon --max-workers=1 :core-protocol:test :controller-core:testDebugUnitTest :library-cache:test :source-adapters:testDebugUnitTest :host-app:testDebugUnitTest :host-app:assembleDebug :host-app:assembleRelease :host-app:assembleDebugAndroidTest :remote-app:assembleDebug :ui-probe-app:assembleDebug :host-app:lintDebug :remote-app:lintDebug :ui-probe-app:lintDebug :controller-core:assembleDebugAndroidTest :host-app:lintRelease :controller-core:lintDebug :core-ble:lintDebug
Set-Location ../phone
flutter pub get --offline --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub --reporter expanded --concurrency 2 --timeout 5m
flutter build apk --release --no-pub
Set-Location android
./gradlew.bat --offline --no-daemon --max-workers=2 :app:lintRelease
```

## Physical checklist at the time of the lab run

**Not tested on the owner’s devices.** The DX340 on Android 13 and the Pixel 9a on Android 17 are reserved for the separate [artwork work](2026-12-30-remote37-offline.md). This task did not deploy to them, change their apps or radios, modify source settings, start playback, change downloads or access saved previews. No GitHub publication or store submission. An upgrade requires both endpoints and breaks access from earlier builds. Keep the existing system bond and app data.

1. After the separate work is released and the owner authorizes an upgrade, check installed and candidate application IDs and APK signers. Preserve the original controller app, issuer credentials, saved media, settings and previews. Do not uninstall to avoid a signing mismatch.
2. On a test player or coordinated upgrade, start with Wi-Fi and data off, Bluetooth on and accurate clocks. Verify legacy approvals are visible but inert. [Create a personal issuer](../offline-installation-certificates.md) outside the checkout in a private local directory. Confirm that the wrong computer ID fails. Import only the verified public authority.
3. Pair a trusted installation and confirm no controls or metadata appear before the certificate or before code approval. Reject a wrong ID and wrong file. Reopen setup after import, verify mismatch handling and then approve the live eight digits. Reconnect after cold launches and a radio cycle. Confirm control, data access and playback separately on each source. An authenticated transport alone cannot demonstrate playback or audio quality.
4. With a disposable controller, revoke access, restart both ends and verify the old file cannot restore a grant. Certify and approve it again. Verify simultaneous control only after separately enrolling all devices.
5. **Blocked on this Windows host** for signed iPhone and Watch builds, their Secure Enclave operations, Apple radio restoration and device behavior. Use macOS with the Apple SDKs, run the project’s iPhone and Watch tests with CryptoKit, sign and test each real installation separately. Keep the Watch foreground during enrollment. Confirm each has a distinct ID for the same player and can reconnect with the computer and network unavailable.
