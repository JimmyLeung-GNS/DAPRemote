# Distribution and wider player compatibility

Owner direction31 October2026: make connection simpler now, aim to support more DAPs next, and consider Google Play for personal installation/updates. These are implementation directions and a distribution feasibility question; no store account creation, payment or upload is authorized by that question.

## Google Play for personal use

Verified against official Google guidance31 October2026. Internal testing can distribute through Play to an email list including the owner's Google account, without a public production launch; testers normally use an opt-in link. It supports up to100 testers. The12-testers/14-continuous-days rule for personal accounts created after13 November2023 is a production-access requirement, not an internal-track prerequisite. A Play Console account has aUS$25 one-time registration fee and identity/device verification requirements. The actual owner's account status has not been inspected.

References: [internal testing](https://support.google.com/googleplay/android-developer/answer/9845334?hl=en), [personal-account production requirements](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en), [developer-account setup](https://support.google.com/googleplay/android-developer/answer/6112435?hl=en).

Current packages are development builds. The shared phone's release variant explicitly uses the existing external debug signing identity; no production-signed App Bundle has been built. Before upload, prepare a durable release/upload key outside Git, Play App Signing, version codes and the required listing/declarations. Plan migration from the installed development signature before changing signing identities; never uninstall the owner's app or lose controller/source preferences to bypass a mismatch. A successful APK build does not establish Play eligibility. [Play App Signing](https://support.google.com/googleplay/android-developer/answer/9842756?hl=en)

Phone Remote and DAP Companion are separate applications. The Companion's optional source-screen browsing uses AccessibilityService and needs the applicable declaration, disclosure/consent and policy assessment. Personal use does not establish approval or a policy exemption. No claim that the app is a disability accessibility tool is intended. The Remote does not request that source-app access. [AccessibilityService policy](https://support.google.com/googleplay/android-developer/answer/10964491?hl=en)

The DX340's installed Play Store package was observed; device certification, account availability and Play installation of these apps have not been tested. Direct signed APK development updates remain available while store preparation is pending. Everyday controls remain Bluetooth-only, regardless of installation channel.

## Player compatibility

**29 December 2026.** The iBasso DX340 is the only physical DAP tested. See [physical results and the separate two-player simulation](test-results/2026-12-29-dap-remote.md#choosing-another-player). A Bluetooth audio connection by itself cannot run Companion.

| What to check | What the result enables |
| --- | --- |
| Android 12 or later, BLE peripheral advertising and a working GATT server | Discovery, pairing and a locally approved link. Verify on the actual firmware. |
| Mango Player and the granted shared Music folder | Native Mango controls and local file selection when the adapter advertises them. |
| Apple Music | Available session controls and downloaded queue actions. Assisted browsing and covers depend on the app version and separate opt-ins. |
| Only one supported app enabled | Remote offers that app. The owner chooses any change of app. |
| Neither app available | Companion can still report the connection. Player, Library and Queue explain what is missing. |

On a second player, enable phone control and choose **Setup → Choose another player** on the phone. Search leaves the first player connected. **Stay with** closes the chooser. In Remote 44 a [saved connection wait](connection-guide.md) can continue while you search. **Keep waiting for** dismisses the other choices. An explicit choice opens the new link. Pair locally and approve the phone on that player if required. **Used before** reflects recent connections and grants no access. Automatic reconnect targets only the last approved identity. Check both physical players after a return trip and after a phone restart.

With an approved player connected, **Setup → Name this player** adds a phone-only label in Remote 44. Verify both players independently. Give each one a different label and restart the phone app. Search for the other player, then try matching labels. The action must still use the chosen device and current scan. Try a fresh installation on a separate test phone only if authorized. No name should transfer between phones.

### Inventory a second Android DAP without installing anything

Connect the intended DAP by USB with debugging already authorized. From the project root, use Python 3.10 or newer with Android SDK platform-tools on PATH.

```powershell
python scripts/android-player-inventory.py --list
python scripts/android-player-inventory.py --list --model DX180
python scripts/android-player-inventory.py --transport <current-number> --model DX180 --save
```

Replace `<current-number>` with the transport number next to the intended model. Use `--adb` with the local ADB executable path if needed. If two devices have the same model, isolate the intended one before choosing. Re-list after changing a cable. The reader selects one current ADB transport, checks the model, USB debugging interface and active Android user, and checks the endpoint again before publishing. It never launches an app, alters the radio or sends playback commands. Omit `--save` to print only. Saved JSON is under the ignored `artifacts/player-inventory/`. Review the build and model fields before sharing.

Replace `DX180` with the exact Android model for a different player. Use quotes around a model containing spaces. The optional `--model` check refuses a mismatched transport or multiple matches before opening a device shell. On Windows, a filtered list with no eligible match also checks the USB interfaces for that model. An attached USB device alone does not establish debugging access or Bluetooth compatibility. See the [DX180 Windows check](test-results/2027-01-01-dx180.md).

#### Check a live Android link without opening the apps

List each model first. Substitute each device's current transport number in the last two commands. Use the connected player's exact model, even when testing another iBasso player.

```text
python scripts/android-player-inventory.py --list --model "Pixel 9a"
python scripts/android-player-inventory.py --list --model DX340
python scripts/android-player-inventory.py --transport <phone-number> --model "Pixel 9a" --link phone
python scripts/android-player-inventory.py --transport <player-number> --model DX340 --link player
```

This mode counts the current Remote client or Companion server connections in the Android Bluetooth service. It requires `--model` and excludes `--source-package`. It discards addresses and unrelated clients. Older Android reports can supply connection ages in milliseconds. An unknown result means the registration could not be measured reliably. It is different from a registered app with zero connections. Count both sides separately. A second connection on the player does not identify a particular phone or Watch. Use the [connection report](connection-reports.md) to check authorization and command outcomes.

#### Read the full inventory

Run without `--link` for these sections.

* **Minimum requirements** covers Companion’s API 31 floor and the exact Bluetooth LE feature. A pass permits further investigation. It does not test the installer, a peripheral advertisement or BLE control.
* **Applications** reports the active user's installed and enabled state for Companion, Mango and Apple Music. A matching assisted version means the version pair is recognized by the existing adapter. The firmware, language, layout, permissions and actual playback are separate checks. A vendor music app outside this list still needs its own adapter.
* **Physical checks** start as `not tested` on every run. Record evidence separately for each model and firmware. Start with installation and BLE peripheral advertising, then protected authorization and one read with the window closed. Check both sleep and audio output changes before attempting source-specific selections. Leave volume unverified until a separate local measurement is authorized.

The app still uses the version checks in `AssistedSource.kt` and its live capabilities. This inventory cannot grant a permission, approve a controller or enable an adapter.

### Check a vendor music app before writing an adapter

When you know the music app's exact Android application ID, add it to a single USB inventory. For example, the following queries Mango on the selected player. Substitute the number shown by `--list`.

```powershell
python scripts/android-player-inventory.py --transport <current-number> --source-package com.ibasso.music --save
```

The optional check limits its service queries to that package and the active Android user. It reads the system media session snapshot in memory. Only version information, service counts and a fixed set of public action names can reach the source report. No session dump, titles, controller identities, custom actions or component names are saved. It skips disabled or missing packages and checks for a changed application or user before returning the inventory. Omit `--source-package` to skip the extra reads.

| Report | How to use it |
| --- | --- |
| `knownSource` | Whether the existing Companion recognizes the application ID. Check exact assisted versions separately. |
| `serviceMatches` | Counts per service action. The same service may match both queries. A match suggests testing a [framework browser](https://developer.android.com/reference/android/service/media/MediaBrowserService) or [Media3 library](https://developer.android.com/media/media3/session/serve-content) client. The app can still decline a client or return no playable items. |
| `session` | For a single active session, lists selected [PlaybackState actions](https://developer.android.com/reference/android/media/session/PlaybackState) advertised at that moment. `not observed` means no matching active session was identified. `unclear` means the format or identity could not be resolved reliably. Recheck when the owner has a song loaded. |

Before adding a source to Companion, verify the public interface with the actual player and firmware. Check that the intended song plays with the display off, including a selection outside the previous queue. A reported play-from-ID or skip action alone leaves browsing and playback **not tested**. Keep other sources and their verification records separate.

### Physical verification for each player

Discovery uses the Companion service UUID. The phone remembers the last approved player's native OS identity. Check source capabilities separately from connection readiness.

The current Android companion and remote require Android12/API31 or newer. DX340 Android13 is the physically tested DAP; no other make/model has been verified. Older Android DAPs need a scoped compatibility investigation, and closed/non-Android operating systems need their own supported integration. Do not promise "most DAPs" or lower minSdk without testing permission, BLE hosting and lifecycle differences.

For each future player profile record model/OS/firmware, installability, BLE peripheral support, background/sleep, output routing/volume, storage and each installed source app's transport/browse/play-selected-item evidence. Keep vendor/source adapters separate from transport and shared phone UI. Preserve existing engines and report unsupported capabilities; no firmware/root/private download extraction or identity spoofing.

The `SupportedSources` allowlist exposed through `SourceRegistry.PACKAGES` contains Mango (`com.ibasso.music`) and Apple Music (`com.apple.android.music`). A connected DAP can have neither app. Remote then explains how to enable an app without presenting a default source as active. Local playback evidence remains scoped to the source version, OS build and device model. The [player volume](connection-guide.md#control-the-player-volume) slider needs a supported local session, current adjustable output and fresh level. Optional listening limits remain separate. Verify the scale and readback on each DAP. A vendor player needs its own adapter and selection tests before claiming full local-library support.

Illustrative research,31 October2026; no market-share claim, purchase recommendation or additional hardware pass:

| Player | Established platform fact | Project status / next gate |
| --- | --- | --- |
| iBasso DX340 | Attached unit Android13/API33 | Partial physical evidence in the dated test reports; full acceptance incomplete |
| iBasso DX180 | [iBasso lists Bluetooth 5.0](https://www.ibasso.com/uploadfiles/download/DX180userguide.pdf#page=6). Windows recognized the USB device. | [Android inventory blocked](test-results/2027-01-01-dx180.md#physical-inventory). Confirm the installed OS, Companion advertising and approved reconnect on this unit. |
| HiBy R6III | Manufacturer manual specifies Android12 | Meets the stated OS floor only; BLE hosting, installed firmware, HiBy playback/browsing adapter and output all NOT TESTED. [HiBy manual](https://guide.hiby.com/en/docs/products/audio_player/hiby_r6iii/guide/) |
| FiiO M23 | Manufacturer lists Android mode and Bluetooth audio/link features | Exact installed OS must be inventoried; audio/link features do not prove the project's custom GATT peripheral or iPhone path. No project adapter/hardware result. [FiiO specifications](https://fiio.com/m23_parameters) |
| Shanling M5 Ultra | Manufacturer identifies its MTouch platform | Separate non-Android integration investigation; the current Android APK is not an established route. No vendor API or project hardware support verified. [Shanling introduction](https://newen.shanling.com/article-IntroM5Ultra.html) |

Primary API references for the current connection work: [Android Bluetooth permissions](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions), [Apple known-peripheral retrieval](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/retrieveperipherals(withidentifiers:)), [public iPhone app Settings URL](https://developer.apple.com/documentation/uikit/uiapplication/opensettingsurlstring). Retrieving a known ID does not establish reachability or authorization; connection and host approval still decide readiness.
