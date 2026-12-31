# First offline pairing with the physical DX340 and an isolated Android test app

A [later offline relay experiment](2026-12-31-offline-relay.md) updated the retained helper in place. Remote 41 and 42 exchanged a single greeting with a simulated player. The physical player was released before the encrypted reconnect and relay could be tested. Keep the updated guest and its original app-owned bond together.

31 December 2026, Hong Kong time. The physical pairing completed at 04:09 HKT. See the earlier [discovery check](2026-12-31-dx340-radio-bridge.md), [two virtual Android devices](2026-12-31-virtual-first-pairing.md) and [Pixel approval rehearsal](2026-12-31-approval-test.md).

**Verified.** Android Bluetooth Settings on the physical DX340 paired with **DAP Lab DVATJ**, a dedicated app running inside the virtual Android phone. The player retained all eight previous Bluetooth identities and added exactly one LE bond. The comparison of the saved controller file matched before and after. The DX340 still showed the same connection labelled Pixel 9a after the test and after the emulator shut down.

**Scope.** The DX340 initiated pairing in its system picker. The virtual app used the PC’s built-in Intel radio as an LE peripheral. It owns the phone-side bond in its private Android storage. Android Settings on the phone and the production Remote app cannot use this bond. There was no new controller authorization, owner PIN, eight-digit approval, installation certificate, playback command, or phone or player update. Leave the saved lab entry and paired virtual phone together.

## Why use an app-owned identity

Windows already had authenticated Classic and LE entries for this player. In a controlled Android 15 simulation a private connection address was followed by the controller’s public identity during pairing. Starting an independent Android system bond on that controller could therefore affect the saved Windows relationship. This behavior is consistent with [Android’s identity-address builder](https://android.googlesource.com/platform/packages/modules/Bluetooth/+/78a8dd1111dfd5b652ec75262f8091d1924868d7/system/stack/smp/smp_utils.cc#632). The [Bluetooth Security Manager specification, section 3.6.5](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core-61/out/en/host/security-manager-specification.html) also supports a random static identity.

The app used Google Bumble 0.0.236 with a fresh static random identity and private identity key, LE Secure Connections, authenticated numeric comparison and its own private store. Controller and host checks restricted the operation to one advertisement and one incoming LE connection. The two checks verified the controller identity, the selected static address and the LE advertising configuration. The app checked the player’s returned identity against the USB-confirmed player before retaining the bond. Only the app stored the virtual phone's bond in the guest. No Windows bonding key was imported or copied. Comparison numbers, device addresses, packet contents and private keys are excluded from this report.

## Test record

| Check | Observed result |
| --- | --- |
| Windows 11 build 26300 | **Verified.** Single Intel AX210, driver 24.20.0.3. Six paired Classic and three paired LE endpoints. No active Windows Bluetooth connections at handoff. Compared the original sets, protection levels and DX340 registrations before and after. Windows reports authenticated encryption on both DX340 entries. |
| Physical DX340 | **Verified.** Android 13, original user, Companion 0.1.0 (1) running. Wi-Fi and mobile data off, no default network, Bluetooth on. The phone's saved approval was checked through a hash of Companion’s controller file computed on the player. No private file was exported. |
| Virtual phone | **Verified.** Android Emulator 36.1.9, API 35 x86_64, fresh `DAPBondClient` with restricted network backends, no SIM, airplane mode, no default route, data and Wi-Fi off. Android's system Bluetooth stayed off. The LE host ran inside `org.dx340.lab.bond` 1.0 (1). This signed release has backup and debugging disabled and requests no internet or system Bluetooth permission. |
| Rehearsals | **Verified.** Paired the same APK with an isolated Android player. Confirmed a saved bond after process restart and refusal of a mismatched peer. A separate one-radio simulation paired two hosts in sequence and reconnected the first over an encrypted link without a second pairing. The command guard rejected 27 invalid or unrelated operations. |
| First physical handoff | **Incomplete.** Companion brought Apple Music over the picker. The Pixel was showing Remote’s Apple Music Library and a paused access message. With permission, sent Home once and verified the Pixel launcher. A subsequent check found the exact test name one page down. Stopped before attempting a timed pairing and returned the radio. Eight player bonds and the existing grant file still matched. |
| Second physical handoff | **Verified.** With the owner’s consent, opened a fresh temporary handoff. Verified the name and location twice on the DX340. Matched the six-digit Bluetooth number on both devices twice before confirming with sharing off. At 04:09:19 the app confirmed an authenticated secure bond with the expected player. At 04:09:22 the one LE connection had closed. No radio command was denied in this session. |
| Existing data and approval | **Verified within the stated checks.** Nine player bonds after pairing. Removing only the new identity from the comparison in memory reproduced the original eight plus the original saved controller file digest. The same active peer was still present and labelled Pixel 9a. Both Companion accessibility entries, notification access and the previous foreground app on the DX340 were restored or unchanged. The Pixel stayed on Android Home after the one authorized press. Its private data was not re-inventoried. |
| Persistence | **Verified.** The test app reloaded the bond after a process restart and again at 04:11:50 following a full guest shutdown and cold boot with no physical transport. The guest label and the one new LE record on the player matched. The guest is shut down and retained locally. |
| Windows restoration | **Verified.** Both temporary USB/IP sessions ended with normal unsharing and MSI removal. The second removal completed at 04:09:45. Intel BTHUSB and ibtusb were back. A passive Windows scan returned nine reports from one source matching the saved DX340. The project’s [two-sided Windows check](../../scripts/verify-windows-pairing-state.py) also confirmed the mutual Classic bond and protection level. No remaining USB/IP service, temporary driver, firewall rule, lab listener or test ADB forward. The isolated Linux lab is stopped. |

**Not tested.** A fresh encrypted reconnect with the physical PC, a live reconnect using the new guest bond, a stock Android phone-side bond on the Intel controller, and the production app’s first-time connection and control flow against this physical player. Windows verification used native paired records and a passive scan. Only the simulation exercised encrypted reconnection. The Pixel did not participate in the pairing and its network settings were left alone. The offline result covers the physical DX340, the guest and the local pairing path. Windows prepared software dependencies separately. No media was played or checked for audio quality.

## Local evidence

The retained virtual device and app are under `work/bond-radio/`. Keep the guest's private data local. The disposable rehearsal guests were removed after testing. The original discovery guest remains separate. No production APK was replaced. The test APK SHA-256 is `3a2daac0bd5e0ece82189d23c848ecacac315174a1fa165f18a2065ffa456a4e`.

The final release build used `android\gradlew.bat -p work\bond-radio\app --offline --no-daemon --console plain --max-workers 2 assembleRelease` after preparing dependencies on Windows. Verified the lab signature and compared the installed APK’s digest. Local evidence includes `artifacts/bond-radio/checks.jsonl`, `live5-transport.txt`, `restore.json` and the two administrator logs and Windows observations under `artifacts/bt-radio/`. Times in these logs use UTC. The prior discovery verifier now limits Windows observations to its original restoration timestamp, since later tests append to the same log.

These read-only checks run from the project root on the Windows test PC. No connected hardware or administrator prompt is required.

```powershell
python -B work/bond-radio/src/guard_checks.py
python -I -B work/bond-radio/src/verify_results.py
python -I -B work/bt-radio/src/verify_results.py
```

**Future use.** A new live handoff needs fresh device and activity checks and owner consent before each Windows administrator prompt. Do not rerun first-time pairing against a saved identity. Keep the PC and Pixel entries and the saved lab identity intact. A later production test needs a distinct system-owned radio identity.
