# Approve a new Android phone on the player

For an iPhone, see [iPhone without a computer](connection-guide.md#iphone-without-a-computer). Both phones use **Add phone**, the same owner PIN and **Codes match**. The Android-specific check below also verifies hardware evidence.

Use this on a DX340 with the direct-approval Companion and the matching Android Remote (version code 39 or later). Keep Bluetooth on. Wi-Fi, a hotspot, a PC and an online account are unnecessary for direct approval. The Android phone needs a supported hardware proof available offline. **Keep your trusted computer and its existing backup** for the optional computer method.

Updating the apps in place keeps existing certificates and approvals. If your phone already connects, leave it paired. You can still use it while deciding whether to enable direct approval. Never uninstall either app or clear its storage to enable this feature.

## Set the owner PIN once

1. On a player with an existing trusted computer, connect **one** Android phone already approved through a computer certificate. Keep that phone connected. In Remote open **Setup → Privacy**.
2. On the DX340 open Companion and tap **Set owner PIN**. On the phone tap **Allow PIN setup → Allow on this player** only if you just started it on the DX340. This permission ends in 60 seconds, when the apps lose their connection or when you leave the player screen. Only a phone with the existing computer approval can confirm this step.
3. Enter a private 6–12 digit owner PIN **twice on the player** and tap **Save owner PIN** within the same 60 seconds. If the window expires, start again from **Set owner PIN**. Avoid predictable dates, repeated digits and reused codes. Keep a private record separate from the player. This does not change Android’s screen lock.

A new player with no trusted computer, controller history or pending request can start with **Set owner PIN** and enter it twice. Take care of first setup yourself before sharing the player. If a configured player has no usable certified Android phone, the [computer procedure](offline-installation-certificates.md) remains available.

On an already approved Android phone, **Setup → Privacy → Check this phone** tests compatibility over Bluetooth. It sends a fresh Android verification chain and proof to this player. It leaves the existing approval in place. It cannot authorize a different phone.

## Test with your current phone

Use **Test phone approval** with an updated Companion, Android Remote build 41 or later, an owner PIN and one approved phone. Keep that phone connected. Finish any artwork sync first. For a Bluetooth-only test, turn off Wi-Fi and mobile data on both devices and leave Bluetooth on.

1. On the phone, open **Remote → Setup → Privacy** and find **Test phone approval**.
2. On the DX340, tap **More options → Test phone approval** and enter your owner PIN on the player. After verification you have 60 seconds to complete the code step.
3. On the phone, tap **Test phone approval**. Keep both apps open. The phone sends fresh Android verification certificates to the player. Once the app is verified, the phone displays eight digits.
4. On the DX340, enter the eight digits, including leading zeros, and tap **Approve test only**. To check rejection first, deliberately change one digit of the *test code* once. Then enter the correct code. Three incorrect test codes close this test. Incorrect owner PIN entries count toward the normal PIN delay.
5. The phone briefly reconnects. Wait for **Test passed** on both screens. Return to **Player** and tap **Refresh player** to check the saved connection. Restore your normal radio settings if you changed them.

You can tap **Cancel approval test** on either device. If interrupted, let the player’s timer expire and start again. Keep your existing pairing and approval. A test cannot approve another device or recover a forgotten PIN.

The test uses the original Bluetooth bond and saved approval to carry a separate, temporary identity. It checks the app, owner PIN, code, and a fresh signed challenge after reconnecting. The temporary identity has no playback or library access. The player removes its temporary record when the test ends. An actual second phone would still have its own first Bluetooth pairing, hardware proof and persistent approval to check.

## Add another Android phone

1. Leave approved remotes connected. Keep their Bluetooth pairings and saved approvals.
2. In Companion, tap **Add phone** and enter the player PIN. This opens a 60-second setup window.
3. In Remote, tap **Connect**. Choose the player and allow Nearby Devices if asked. Confirm matching Bluetooth pairing numbers if prompted. Connect shares Android app verification for this setup. If Remote asks, tap **Verify this app**.
4. Compare all eight digits shown in DAP Remote and Companion. Tap **Codes match** on the player only if all eight match. If the device is unexpected, the codes differ or the phone shows no code, cancel.
5. Wait for the connection. Reconnect your other approved remotes if needed.

Leaving the player display off, expiry, cancellation or loss of the setup link ends direct approval. A new attempt has a new code. Older Companion versions can ask you to type the digits instead. You can revoke a lost phone under **More options → Controller access → Show saved controllers**. This leaves any copies on that phone intact.

## Which code goes where?

| Item | Where to use it | When |
| --- | --- | --- |
| Owner PIN | DX340 only | Start direct setup, change the PIN or change the trusted computer |
| Eight digits in DAP Remote | Compare both screens and tap Codes match on the DX340 | Add phone and configured account approval. Tests and computer certificates still use a number field |
| Android Bluetooth pairing numbers | Compare on both screens | System pairing when prompted |
| Backup passphrase | Your private computer prompt | Export or recover the offline issuer on a PC |

**Change the PIN** under **More options → Show advanced controls → Change owner PIN**. Enter the current PIN first, then enter and confirm the new one within 30 seconds. Existing grants stay valid. After three incorrect PINs, wait a minute. Further failures increase the delay to 5, 15 and then 60 minutes. Restarting the app retains the penalty. A successful PIN check resets it.

**Forgot the PIN or direct verification failed?** Existing approved remotes can reconnect. Disconnect them and choose **More options → Use a computer certificate** on the player to follow the [offline certificate steps](offline-installation-certificates.md#2-certify-one-phone-or-watch). A trusted computer can certify other installations, still requiring eight digits. The backup passphrase cannot reset the PIN. There is no remote PIN reset. Keep both clocks accurate and keep the trusted computer configured. If setup shows an installation ID or an accepted certificate, finish that certificate flow. Never revoke a working phone to test direct setup.

## What is verified offline

Companion checks Android’s hardware-signed evidence for this session, the phone app’s package, minimum version and exact signing identity, verified boot and a locked bootloader. It also verifies a fresh signature by the Remote installation. The signing identity in this development build is shared by the two Android apps. A differently signed build needs the computer path. The [Android key attestation documentation](https://developer.android.com/privacy-and-security/security-key-attestation) describes certificate verification and [hardware and app identity fields](https://source.android.com/docs/security/features/keystore/attestation). This verifies a signing identity under those assumptions. It cannot guarantee a compromised device is safe.

Companion pins supported Google RSA and EC root keys and checks each certificate against a [public status snapshot](https://android.googleapis.com/attestation/status) from **30 December 2026**. It cannot discover later revocations without a newer snapshot. The app makes no online verification request. Some Android devices lack a usable hardware chain, require OS provisioning or use a newer trust anchor. In those cases direct approval stops. Use the computer procedure offline. See [Android Keystore availability](https://developer.android.com/reference/android/security/KeyStoreException#ERROR_ATTESTATION_KEYS_UNAVAILABLE).

The player stores a salted PIN verifier and retry state in its private no-backup directory. It uses a separate Android Keystore key to authenticate that state and the direct grants. It stores the approved installation fingerprint, local grant, issue time and bond association. It does not save a PIN, temporary verification chain or Windows signing key. Direct approval lasts up to 1,825 days. Daily control still requires the saved bond, current approval and fresh signed traffic. A new installation or an expired grant needs new approval.

For maintenance see [DPA1 on the wire](../protocol/specification.md#direct-android-approval-dpa1) and [verification results](test-results/2026-12-30-direct-approval.md).
