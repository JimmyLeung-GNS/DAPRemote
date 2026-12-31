# Offline discovery of the DX340 from a virtual Android phone

31 December 2026, Hong Kong time. Windows 11 build 26300. See also the [two-emulator pairing trial](2026-12-31-virtual-first-pairing.md) and [physical approval test](2026-12-31-approval-test.md).

## Purpose and limits

**Verified.** A separate virtual Android phone received four matching BLE scan results from one advertising source using the PC's internal Intel AX210 (USB 8087:0032). The first arrived 504 ms after the scan started. The PC's saved DX340 was the single matching device in passive Windows scans before and after the experiment. Discovery here means receiving the service UUID in a live Android `ScanCallback`. A match on Windows alone is a range check. It cannot establish a link in Android. The test excludes connecting, pairing, authentication, control, app data changes and audio playback.

## Preparation and checks

* **Verified · player.** DX340 Android 13, original user. Bluetooth on, Wi-Fi and mobile data off, no default network. Companion was running. Recorded a comparison marker over the bond list and a device-side hash of the approval store. The baseline had eight bonds. No physical-device installation, app restart or settings change was needed. No Pixel 9a commands, owner PIN, approval codes or issuer were used.
* **Verified · Windows.** Intel driver 24.20.0.3 with the Windows Bluetooth service and Intel filter. Six paired Classic devices and three paired LE devices, including one authenticated DX340 entry on each transport. No active connections at the initial check. A passive, service-filtered Windows scan received eight reports from one source matching the saved DX340. No device addresses or pairing data are included in this report.
* **Verified · isolated phone.** Android Emulator 36.1.9, new API 35 x86_64 image without SIM or accounts, networking restricted at startup. Checked airplane mode, Wi-Fi, mobile data, default network, routes, Bluetooth status and zero saved bonds. Explicitly disabled the guest mobile-data flag before installation when it was still set despite there being no usable network.
* **Verified · scanner.** Used a disposable APK with only `BLUETOOTH_SCAN`, the [same service UUID](../../android/core-protocol/src/main/kotlin/org/dx340/remote/protocol/Framing.kt#L8) and low-latency filter as [Remote](../../android/core-ble/src/main/kotlin/org/dx340/remote/ble/BleCentral.kt#L253). The [Companion advertisement](../../android/core-ble/src/main/kotlin/org/dx340/remote/ble/BlePeripheral.kt#L106) intentionally omits the personal adapter name. No connect or internet permission. Verified the installed APK's SHA-256 as `faff5f06543ab902d9f11934ecfa63bcf7dbbf920bc5cb4a267f9dffc5db16d9`. This test exercises Android's BLE scan API separately from the production app's connection flow.
* **Verified · negative controls.** A 45-second scan on the stock emulator returned zero matches. The first empty Bumble controller did not support the Android vendor startup probe and Secure Simple Pairing feature set. Retested through the Android SDK's isolated virtual controller, with no test beacons. Restricted bridge startup succeeded and a second 45-second scan also found zero matches.
* **Verified · isolation.** Restricted the packet streamer to one loopback connection from the named emulator process. Excluded controller key storage from the guest's reported capabilities after observing a stored-key cleanup request on the disposable SDK controller. The restricted run sent no stored-key management commands and rejected two attempts to enable Classic page scanning. The Windows bridge and Linux endpoint each restrict commands to controller initialization and scanning. Link setup, bond management, advertising, incoming connections and payload traffic are blocked. Verified the local binary pipe in both directions.
* **Local environment.** Imported a separate Alpine 3.22.8 distribution named `DAPRadioLab` on WSL2, with no Bluetooth daemon. Prepared Google's [Bumble packet streamer](https://google.github.io/bumble/platforms/android.html), a Linux USB transport and the [Windows USB/IP transport](https://learn.microsoft.com/en-us/windows/wsl/connect-usb). Prerequisites were downloaded on the development PC during preparation. The discovery path requires no online service. The signed usbipd-win 5.3.0 x64 installer matched the [release](https://github.com/dorssel/usbipd-win/releases/tag/v5.3.0) SHA-256 `1c984914aec944de19b64eff232421439629699f8138e3ddc29301175bc6d938`.

## The physical radio test

After the owner approved a single Windows administrator prompt, temporarily installed the signed USB/IP service, limited its inbound firewall rule to the private WSL guest and verified the radio identity. Used ordinary sharing, without forced binding or replacing the Intel driver. The player, the phone and any other USB devices were excluded from sharing.

| Step | Result |
| --- | --- |
| Transfer | **Verified.** At about 03:05:26 HKT the WSL guest obtained the actual AX210. The Linux process used the exclusive USB interface. Local controller version reads returned manufacturer 2 and HCI version 13. Only the dedicated Android emulator connected to the local packet streamer. |
| Initial attempts | **Recovered.** The first boot needed an additional local status read. The second needed Android's minimum encryption key size command. Included the local initialization operations and required a full 16-byte minimum. Both attempts ended before any matching scan report. No stored-key or pairing command was sent to the radio. |
| Live scan | **Verified.** The guest issued LE scan commands to the physical radio. The bridge forwarded matching service reports from a single source. Android saw four results for `e7e01000-4a76-4b53-9c8f-c7a12b00d340` on the third boot. No service reports were generated in software. Airplane mode, no default route, Wi-Fi and mobile data off, Bluetooth on and zero Bluetooth bonds verified in Android before and after. The DX340 separately had no default network and both data radios off. |
| Protection | **Verified.** Companion remained running. Eight player bonds and the comparison marker for the bond list and saved controller file matched before, during and after. No new virtual phone bond. No attempt to connect or request approval. The Pixel was left alone. Its private data was not read or re-inventoried. |
| Return | **Verified.** Shut down Bluetooth in the guest and closed the emulator and USB transport. The AX210 was unshared at 03:08:34 HKT. Temporary software removal succeeded at 03:08:42. The original Intel driver, service and filter were present and healthy. Windows’ two pairing sets and protection levels matched, and a new passive scan again returned eight reports from the known DX340. No temporary Windows service, system driver, firewall rule or listening port remained. No restart was needed. |

| Android callback | Elapsed time since scan start | Signal |
| --- | ---: | ---: |
| 1 | 504 ms | −63 dBm |
| 2 | 504 ms | −58 dBm |
| 3 | 647 ms | −54 dBm |
| 4 | 759 ms | −63 dBm |

These are individual callback measurements from one run. They do not establish a typical discovery time or prove that all four results were distinct over-the-air packets.

## Evidence and reuse

The separate Android virtual device `DAPRadioScan` and WSL distribution `DAPRadioLab` are stopped. The isolated tools, guest data and verified installer remain local under `work/bt-radio/`. Evidence under `artifacts/bt-radio/` includes `scan.jsonl`, `windows.jsonl`, `live3.jsonl`, `live3.err`, `admin-run1.txt` and `restore.json`. Logs use UTC. Run `python -I -B work/bt-radio/src/verify_results.py` from this checkout to recheck the evidence offline. This check requires no administrative access or attached devices.

The handoff helper was specific to this local network and this run. Do not replay it blindly. A new handoff needs fresh identity, address, driver and usage checks and the owner's approval before any Windows administrator prompt. No automatic restart or sharing is configured.

**Untested.** Android recognized the expected service and no cryptographic identity check was attempted. A real bond, app verification, eight-digit enrollment and playback from this virtual phone remain untested. The PC already has a relationship with the DX340. Reusing its physical radio for a different Bluetooth host’s pairing could disrupt that relationship. Preserve the Pixel's existing bond and approval.
