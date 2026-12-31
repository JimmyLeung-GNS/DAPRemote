# One-message offline Bluetooth relay

This is an Android 15 emulator experiment for a **returning, already authenticated Bluetooth bond**. It has no playback or enrollment path. Neither production app needs a change. See the [test record](../../docs/test-results/2026-12-31-offline-relay.md) for the builds and scope.

## Two separate links

1. The unmodified Android Remote uses its normal Bluetooth stack. It pairs with a conspicuously named `DAP Relay` accessory inside an isolated Android SDK radio simulation. The accessory uses its own random static address, comparison and keys.
2. The emulator helper owns a different, pre-existing bond with the player. It runs a [Bumble](https://google.github.io/bumble/platforms/android.html) LE central on a separate transport. It loads that record read-only, resolves the saved peer, restores encryption and reads the protected service information. New player pairing is refused.
3. The helper reassembles the Remote's first request. Only a version 1 `HELLO` with the expected fields, app protocol versions and key encoding can pass. It forwards those exact bytes in frames sized for the player. The player validates the app key and supplies the challenge.
4. The helper validates the matching reply and **closes the player link before delivering the reply** as indications. The test waits for confirmation of those indications. In computer-certificate mode it returns ATT write-not-permitted for the next frame. It inspects only the frame and `DAS1` headers, and never assembles or forwards the signed body. Remote can show “Bluetooth write failed (3)” at this deliberate stop.
5. `src/return_policy.py` checks one outgoing central link. The default probe permits no attribute writes. In the opening exchange, `src/bounded_att.py` derives handles from discovery, permits one indication subscription, enforces ordered framing and checks the completed opening message before letting the final fragment through. The same checks run in the two local radio helpers. The inherited peripheral commands in the older base policy are unavailable through this central gate.

The regular app receives the player's challenge through the relay. There is no cloned player identity, key export, terminal approval or new controller. The encrypted links end at the lab helper, which can see the opening messages. This is a local test setup on a trusted PC, with no claim of end-to-end authentication through an untrusted relay.

## Safe checks without hardware

From the project root, this suite uses Python 3.11 and synthetic packets. It needs no emulator, ADB, Bluetooth adapter, signing key or administrator prompt.

```powershell
python -I -B scripts\offline_relay\src\test_boundaries.py
```

## Rebuild the unsigned helper from the local cache

The project lives outside the production Android and Flutter builds. The local Windows build uses Android SDK 35, the repository's Gradle wrapper, a Java 17 compatible JDK, cached Android and Chaquopy plugins and Python 3.11. The lab runs only on the x86-64 Android 15 emulator. It has foreground service permission, a non-exported short service, backup disabled and no Android internet, storage or Bluetooth permissions. The controller channels are provided locally through ADB.

`prepare.py` checks the pinned local Python packages under `work/bt-radio/lib` and the four Android-compatible wheels under `work/relay/wheels`. It stages the helper under `work/relay/unsigned`. The package index is disabled. The cache, virtual phones, local hardware supervisor and test signer stay on this PC.

```powershell
$env:DAP_LAB_PYTHON = (Get-Command python.exe).Source
$env:PIP_NO_INDEX = '1'
$env:PIP_DISABLE_PIP_VERSION_CHECK = '1'
python -I -B scripts\offline_relay\prepare.py
if ($LASTEXITCODE -ne 0) { throw 'Check the offline dependencies' }
.\android\gradlew.bat -p work\relay\unsigned --offline --no-daemon --max-workers 2 assembleRelease
```

This produces an **unsigned** helper. It leaves every device alone. Preserve the original signed installation, the matching emulator data and the separate local test signer. The retained app expects the original no-backup bond store and cannot create a replacement player bond. Never clear it, reinstall after uninstalling it or hand the Windows adapter to Android's system pairing UI.

## Live test boundary

The local operator uses an attended Windows radio handoff, an idle approved phone and the player's normal computer-certificate setup window. The operational scripts and the saved device markers are in the ignored local workspace. The owner must be asked before each Windows administrator prompt. Never use a visible code, comparison value, bond file or private key as a test log. Check the original Windows registrations, the Pixel connection, the player controller store, the absence of a pending request and the return of the driver and network settings on every live run.
