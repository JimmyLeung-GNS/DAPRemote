# Offline relay with the saved virtual phone

31 December 2026, Hong Kong time. See the [original DX340 bond](2026-12-31-dx340-isolated-bond.md), [radio discovery test](2026-12-31-dx340-radio-bridge.md) and [lab code and offline build](../../scripts/offline_relay/README.md).

**15:41 HKT handoff. Verified in simulation. Physical reconnect and relay not tested.** The devices were released for unplugging while the separate artwork review was still running. No relay session used the PC radio, opened an administrator prompt, changed a physical network setting, disconnected the approved Pixel, opened a setup window on the DX340 or installed a physical app. No certificate request or new grant was made by this experiment. The shared artwork report covers the separate device activity and remaining network restoration. In particular, check the DX340’s original Wi-Fi setting on its next connection.

## Test boundary

The owner asked for an encrypted reconnect followed by a real exchange with the ordinary Remote app, stopping before a certificate request or control grant. The owner allowed a temporary normal Disconnect and reconnect on the Pixel and opening Companion’s computer-certificate setup on the DX340. Keep the Windows and Pixel relationships and the saved lab identity intact. The lab does not use the real owner PIN, an eight-digit code, the offline signing key or the backup passphrase.

The virtual phone's Android Bluetooth stack talks only to a local simulated accessory named DAP Relay with its own comparison and bond. A separate helper on that virtual phone owns the previously saved DAP Lab bond. The helper terminates both links. The phone OS has no access to the saved DX340 bond and the player sees no new Bluetooth pairing from this process.

A read-only probe must first resume encryption, discover the service and read its protected information. A new link then permits an indication subscription and a single valid protocol v1 `HELLO` from Remote. Reframing keeps the exact message bytes. The guest validates the matching challenge, closes the player connection and then delivers the reply to Remote. The following signed frame is refused locally. This leaves the player without a path for `AUTHORIZE`, enrollment or playback commands. Delivery alone would not prove installation authentication or control.

## Verified in isolation

* Two API 35 Android 15 emulators ran without Wi-Fi, cellular data or a default network route. Separate SDK radio instances separated the simulated player from the simulated accessory.
* The first rehearsal used unmodified DAP Remote 0.2.0 build 41, matching the Pixel at that time. The simulated player ran the same Companion APK as the Android 13 DX340. The lab app used release signing for the original test identity, with Android backup disabled and no Android internet or Bluetooth permission.
* Three encrypted read rehearsals completed with the one existing simulation bond and no attribute writes. The first build's protected read failed until the helper negotiated the ATT MTU. A later cold-start check waited for the actual setup title. The emulator protocol guard also refused to use two identical simulated controller addresses. Reserving the first controller slot on the rehearsal phone's own simulator gave it a distinct address.
* The direct setup rehearsal of the relay reached **Verify this app** in the ordinary Remote. The button remained untouched. A disposable, unrelated test authority in the virtual player then enabled two computer-certificate rehearsals, including one after a cold boot. The helper delivered a matching challenge and refused the first signed follow-up locally each time. The virtual player's controller file stayed unchanged. Remote's expected end screen reported a Bluetooth write error with status 3.
* The sixteen packet and policy tests passed on Windows and Linux. They cover wrong peers, ambiguous advertisements, mismatched encryption events, malformed and duplicate messages, fragmentation, unauthorized operations and an attempted second write. The guards record success only after validation.
* The retained guest app was updated in place using the same lab signer. Its original bond was checked after each upgrade. Android in that guest paired separately with its local accessory, using two comparison checks and no contact sharing. It retained the player bond inside the helper and one emulator-only system bond.
* While waiting for the hardware, a separate [artwork test](2026-12-31-remote42-artwork.md) updated the Pixel to build 42. Both virtual phones received that exact, original-signed Remote release in place. Each retained its local bond, helper, Remote app ID, data directory identifiers and permission flags. With build 42 and the simulated player, both links encrypted, the protected read passed, 23 frames carried one opening message and the matching challenge reached Remote. The helper closed the player link first and refused the signed follow-up locally. The simulated controller file matched and Remote displayed the expected status 3. The regular app was unmodified throughout.
* A separate unsigned build ran from a fresh staging directory with Gradle offline and package indexes disabled, using four locally verified wheels. The reviewed Python syntax trees matched the working sources and both sets of four packaged modules matched their respective sources. The unsigned package was never installed.

## Physical baseline

Before any handoff, the Windows pairing inventory changed from six to five Classic registrations. The cause is unknown. Both original DX340 entries and their authenticated encryption levels matched, and the original set of three LE registrations matched. The owner authorized the stable current set with no active connections. Repeat checks confirmed five Classic, three LE and zero active links. This is the baseline for this test.

The initial USB checks found the approved Pixel link, the nine expected DX340 Bluetooth identities, an unchanged controller store, a trusted computer and no pending request. A separate artwork test was using both devices, so the live exchange had to wait.

## Handoff and next physical check

The [certificate enrollment](2026-12-30-physical-installation-certificates.md), [owner PIN setup](2026-12-30-direct-approval.md), [owner-run offline approval test and accessibility restoration](2026-12-31-approval-test.md), [virtual first pairing](2026-12-31-virtual-first-pairing.md) and [first physical lab bond](2026-12-31-dx340-isolated-bond.md) are separate completed checks. The original Pixel retained its computer certificate. The successful approval rehearsal used the approved phone. Neither that result nor the simulated relay establishes a permanent grant to a different phone. The later [artwork work](2026-12-31-remote42-artwork.md) is the source for the Pixel’s last observed build and preview count.

The test emulators and Linux helper were stopped and the local forwarding checks were clear before unplugging. Keep the paired Android emulator, its app data, the local lab signer and the original radio environment on this Windows PC. A source checkout on another PC or a Mac cannot supply this bond. No owner credentials, issuer, backup, device markers or lab image belong in the repository.

For a future attended run on the original Windows host, first verify both devices are free, identify the installed builds and recheck the approvals, previews, radio settings and Windows pairings. Check for zero active Bluetooth devices and ask the owner before any new administrator prompt. Use the ordinary Pixel Disconnect, then the DX340 computer-certificate window. Check the protected read with zero writes before the single opening exchange. Stop before any saved request or grant. Restore the original Pixel link, foreground, network settings and Windows driver, then compare the approval store, installed apps, saved previews and bond inventories. Do not recreate the lab bond if a check fails.

## Local verification

| APK | Verified SHA-256 |
| --- | --- |
| Signed lab helper 3, `work/relay/relayA.apk` | `cc240e4384e9547f5f4c426c76ec1a3db01f6c03538cfc4ab04a2008b85357b1` |
| Remote 41 | `c15dcd6bd6b4d9d46118ce638011e558344f1095ce20f6d936ad58e1d4b0befd` |
| Remote 42 | `497f07ee45ee09fa35b14ae3ab5deebfff6750ac94c3ef40c7f78a499ab6bee2` |
| Companion 1 | `6c5a1a99d933e998cf5047d7a68c66befe572a8b360495ba9810d7a232070d80` |

The source-only tests use no hardware. The evidence reader uses local records under `artifacts/relay/` including `checks.jsonl`, `boundary-windows-16.txt`, `boundary-wsl-16.txt` and `source-build.log`. The retained guest, its no-backup files, signing files, machine-specific scripts and local evidence stay outside Git. Timestamps in the evidence use UTC.

```powershell
python -I -B scripts\offline_relay\src\test_boundaries.py
python -I -B scripts\offline_relay\check_evidence.py --simulated
```

Both commands passed on Windows. The boundary suite also passed in the isolated Linux lab. The offline Gradle build and local source comparison passed. The physical evidence check has no completed session to verify.
