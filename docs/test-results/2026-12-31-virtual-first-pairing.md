# First Bluetooth pairing with two offline Android emulators

31 December 2026, Hong Kong time. Windows, Android Emulator 36.1.9.0. See the [physical approval test](2026-12-31-approval-test.md) for the separate owner PIN rehearsal with the already paired Pixel.

**Use an isolated virtual player as well as a virtual phone. Leave the Pixel 9a and DX340 paired.** When the player loses a bond, Companion can discard the matching phone approval on service startup. Recreating the bond alone does not restore approval.

## Test setup

* Two new Android 15 (API 35, x86_64) Android Virtual Devices shared a local simulated Bluetooth radio environment. Companion ran on DAPBondLabPlayer and the Flutter Remote on DAPBondLabPhone. Each ADB command checked a test serial and its corresponding AVD name. Neither physical device was a test target. No Android account, personal content, phone backup, original issuer or production controller credentials were needed.
* Installed the same APKs as in the physical approval test. Compared each local and installed base APK by SHA-256. Android runtime permissions were pre-granted to focus on Bluetooth pairing. The initial runtime permission dialogs were outside this test.
* The emulator network backends were restricted at launch. Before installing the apps, switched both guests to airplane mode, disabled Wi-Fi and mobile data and enabled Bluetooth. At checkpoints, verified Bluetooth ON, no active default network, no internet network and no usable default route on either guest. Local ADB was used for test input, observations and transfer of the disposable public certificate files and request. Pairing and the app connection ran over virtual Bluetooth.

| Role | APK | SHA-256 |
| --- | --- | --- |
| Virtual player | Companion 0.1.0 debug (1) | `6c5a1a99d933e998cf5047d7a68c66befe572a8b360495ba9810d7a232070d80` |
| Virtual phone | Remote 0.2.0 release (41) | `c15dcd6bd6b4d9d46118ce638011e558344f1095ce20f6d936ad58e1d4b0befd` |

## Observations

| Result | Evidence |
| --- | --- |
| Verified · first Bluetooth pairing | Started with zero bonds and no app data. Used a synthetic owner PIN to open setup. Both Android dialogs displayed the same six-digit number. Accepted both with contact and call history sharing off. Each Android bond count reached one. Companion still had zero approved controllers. |
| Recovered · first connection | Remote reported “Secure connection failed (1)” on the first protected subscription. The Android bond persisted. Reopened setup and selected Connect again. No second pairing was required. |
| Blocked · direct proof | Remote reached “Verify this app” and then reported that direct verification was unavailable. No approval code or controller grant resulted. Direct hardware verification was not bypassed. |
| Verified · offline certificate | Trusted a new disposable issuer only in the virtual Companion. Its private key lived in the test process. A mismatched installation ID was refused. The matching request was signed, the signature verified and the issuer stopped. Importing the certificate left one waiting record and no approved controllers. |
| Recovered · virtual player UI | Android reported a 5,003 ms input timeout while entering the code. The main thread sample was in `HardwareRenderer.nSyncAndDrawFrame`. The cause is unconfirmed. The window expired without a grant. Raised only the two emulators from idle to below-normal scheduling priority and relaunched the virtual Companion. |
| Verified · eight digits | Reopened setup. A wrong code was rejected with the certificate still waiting. The correct code yielded one certificate approval and both screens reported a connection. |
| Verified · restart | Stopped both app processes, checked their absence and relaunched them. They reconnected without another code. The controller store digest was unchanged, both Android bond counts remained one and neither guest reported another app timeout during the restart. |
| Verified · forgetting a bond | Stopped both apps, forgot only the virtual devices in Android Settings and checked both bond counts were zero. The stored test approval was still present before relaunch. Companion removed that approval at startup while retaining the test authority. See [HostService](../../android/host-app/src/main/kotlin/org/dx340/remote/host/HostService.kt#L416) and [ControllerApprovalStore.retainBonded](../../android/host-app/src/main/kotlin/org/dx340/remote/host/ControllerApprovalStore.kt#L248). |
| Verified · cancellation | After forgetting, Remote required a separate selection on the player chooser. Opened setup again and selected the virtual player. Cancelling the matching Android pairing at the player left both guests with zero bonds, zero grants and no request. |
| Verified · pairing again | Selected the advertised player and accepted matching system numbers on both devices. Each Android bond count returned to one. This pairing reached certificate setup without a connection retry. Companion held a fresh request, zero grants and zero waiting certificates. Each displayed installation ID matched the corresponding public request. The ID differed between the two runs despite no app reinstall. Remote [opens its signing identity by peer address](../../android/controller-core/src/main/kotlin/org/dx340/remote/controller/RemoteModel.kt#L560) and [separates player identities](../../android/controller-core/src/main/kotlin/org/dx340/remote/controller/ControllerIdentity.kt#L14). The exact cause of the change was not established. |
| Verified · cleanup | The temporary signing process exited after issuance. Stopped the two named AVDs, checked their paths and process exit, removed them with Android SDK AVD Manager and verified the private AVD directory was empty. |

## Repeating the check safely

1. Create two clean Android Virtual Devices in a dedicated AVD directory. Use [Android Emulator Bluetooth support](https://developer.android.com/studio/run/emulator-networking) with a local simulated controller for each. This run used the installed Google Play API 35 x86_64 image, separate console ports 5574 and 5576, no snapshots or SIM and restricted Wi-Fi and cellular emulation.
2. Check the AVD name against each emulator serial before targeting it. Verify an empty bonded list with `dumpsys bluetooth_manager`. Check airplane mode, Wi-Fi, mobile data, Bluetooth and default network state with `cmd connectivity airplane-mode`, `cmd wifi status`, `settings get global mobile_data`, `dumpsys bluetooth_manager` and `dumpsys connectivity`.
3. Install Companion on the virtual player and Remote on the virtual phone. On Companion, use a new test PIN and enable phone control. Open setup, tap Connect in Remote and choose the advertised player if prompted. Check Android notifications on both sides. Only confirm matching Android numbers. If the protected subscription fails, check the bond first and reconnect inside a fresh setup window.
4. Check for zero approved controllers after pairing alone. For full certificate testing, generate a separate disposable test authority. Follow the [installation certificate procedure](../offline-installation-certificates.md) entirely inside the test environment. Test wrong and correct codes and a cold restart before any deliberate bond loss.

Local evidence in `artifacts/firstbond/pairing.jsonl` and `artifacts/firstbond/emulator-evidence.txt` uses UTC. No personal PIN or pairing codes are included.

## Limits

The virtual player exercises Companion on Android 15. Physical DX340 firmware, a second phone’s hardware-backed proof, real radio behavior, media playback and physical first-attempt reliability remain untested here. A virtual phone could be connected to a physical Bluetooth controller through a [local Bumble bridge](https://google.github.io/bumble/platforms/android.html) using a [compatible dedicated adapter on Windows](https://google.github.io/bumble/platforms/windows.html). That would be a separate hardware experiment and would add a real Bluetooth bond on the player if accepted. No bridge or Windows Bluetooth changes were made.
