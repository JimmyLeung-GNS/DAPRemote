# Certify a Remote installation offline

This is the **computer certificate option**. It remains available alongside [direct approval on the DX340](direct-approval.md). Your trusted computer signs an installation’s key. You still enter eight digits from Remote on the player. Subsequent connections need only Bluetooth. Each installation has its own key for each player. Sign the Watch separately even when its paired iPhone is already approved.

**Start with a genuine copy of Remote that you installed or verified yourself.** The certificate records your decision to trust a particular key. It proves that the connected app can use that key when it signs a fresh request. It cannot tell you who published an unfamiliar app or whether a device has been compromised. An app that looks like Remote could display its own ID. Never sign solely because you received a request or saw the right Bluetooth name.

## What you need

- Matching versions of Companion and Remote with installation certificates. Preserve their existing app identities, data and Bluetooth pairings. Before updating a device use the [installation checks](installation.md). Existing certificate approvals remain valid. Address-only and key-only records still need verification. Do not uninstall the apps to change signing identities.
- An offline computer you control, an interactive terminal and a way to copy files between that computer and the **DX340**. USB file transfer works without a network. The phone and Watch never need to handle key files.
- Python 3.10 or later and the Python `cryptography` package, version 42 or later. The signing tool uses [X.509](https://cryptography.io/en/latest/x509/reference/) from this package. It does not download dependencies. On this Windows development PC they were already installed. If preparing another computer, bring trusted compatible packages to it before setup. You can install local packages with `python -m pip install --no-index --find-links <local-wheel-folder> "cryptography>=42"`.
- Correct date and time on the computer and player. No network time service is required.

Run the commands below in PowerShell from the project or the extracted issuer kit. On macOS or Linux, use the equivalent Python 3 command and a private, unsynced directory outside the project. Check the available interpreter before creating an issuer.

```powershell
python -c "import sys, cryptography; print(sys.version.split()[0], cryptography.__version__)"
python scripts/installation_certificates.py --help
```

## 1. Trust your computer once per player

If you already have an issuer, use it again. Choose one protection method when creating a new one. Keep the folder outside the project and cloud sync folders. Never type a passphrase into chat, a script or command arguments.

### Windows account

The Windows option needs `pywin32` as well as `cryptography`. The tested PC has both. Use a local NTFS drive. The account tool encrypts a random password with [Windows Data Protection](https://learn.microsoft.com/en-us/windows/win32/api/dpapi/nf-dpapi-cryptprotectdata) for the current user. The key remains encrypted. **Programs running under your Windows account can also use this issuer.** Protect your Windows session. A separate backup is important before resetting Windows or changing PCs.

If you used this option on the original PC, you can check the issuer and make a portable backup immediately.

```powershell
$issuer = Join-Path $env:LOCALAPPDATA "DAPRemote\OfflineIssuer"
python scripts/installation_certificates.py show "$issuer"
```

**Only for a new Windows issuer**, if one has never been created, run the following once.

```powershell
$issuer = Join-Path $env:LOCALAPPDATA "DAPRemote\OfflineIssuer"
python scripts/windows_installation_issuer.py init "$issuer"
```

#### Back up the Windows issuer

If your player already trusts this computer, **keep your existing issuer**. The issuer tools and APKs do not include its private key. You can use the paired phone without opening this folder. Make a portable backup before resetting Windows, deleting this user profile or switching PCs.

Run this from the project or the extracted kit in a private terminal. Choose a new local folder outside the issuer folder. Enter a unique passphrase of at least 16 characters twice at the hidden prompts. The example writes the portable copy locally. Move the resulting two files together to secure offline storage and keep the passphrase separately.

```powershell
$issuer = Join-Path $env:LOCALAPPDATA "DAPRemote\OfflineIssuer"
$backup = Join-Path $env:LOCALAPPDATA "DAPRemote\PortableBackup"
python scripts/windows_installation_issuer.py backup "$issuer" "$backup"
```

The tool checks that the copy opens with the new passphrase before it saves the backup. Keep `dap-passphrase.dpapi` with the original encrypted key on this PC. Copying the Windows folder alone is unreliable for recovery on another computer.

#### Use the backup on another PC

**The backup passphrase belongs on the computer only.** The DX340, phone and Watch never need it. Use it to open the portable signing key for a recovery check or to sign an installation certificate. The original Windows issuer can still use your Windows account. Previously approved remotes keep working over Bluetooth.

Copy `dap-authority-key.pem` and `dap-authority.cer` together into a private folder outside the extracted tools. Keep your passphrase somewhere separate. Use the current tools or the portable recovery kit. From the extracted kit, adjust the path to your copy and run this read-only check in a private terminal.

```powershell
$backup = Join-Path $env:LOCALAPPDATA "DAPRemote\PortableBackup"
python scripts/installation_certificates.py verify "$backup"
```

Enter the passphrase at the hidden prompt. Look for **Backup verified** and compare the displayed computer ID with the original. The `show` command reads only the public certificate. Never run `init` to restore the existing issuer. For a new installation, use the passphrase option in step 2 with this folder as the issuer. Enter that installation’s eight digits on the player in step 3. Neither the backup nor a computer is needed during routine connections.

### Passphrase

Use this option on any supported computer for an issuer that prompts you for your own passphrase every time. Pick a **new, private folder**. Use a local terminal with hidden passphrase input. The tool asks for a unique passphrase of at least 16 characters and asks you to repeat it.

```powershell
$issuer = Join-Path $HOME "DAPRemote-issuer"
python scripts/installation_certificates.py init "$issuer"
```

### Import the public certificate

Both options create the following files. Windows account protection also creates `dap-passphrase.dpapi` on the computer. Keep the private material and its backup secure. Anyone with the key and its password can issue certificates.

| File | Where it belongs |
| --- | --- |
| `dap-authority-key.pem` | Encrypted private signing key. Keep it on the trusted computer and its secured backup. Never put it on the player, a phone, in an app build, in the project or in a report. |
| `dap-authority.cer` | Public certificate. Copy just this file to **Download** in the player’s internal storage. Use Companion’s picker to open it. Do not install it in Android’s system certificate store. |

Open **Companion → Import trusted computer** and select `dap-authority.cer`. Enter the **32-character computer ID** shown in the terminal. Letters A–F, digits, spaces and optional grouping hyphens work. The player checks the value before saving trust. If it does not match, stop and check the computer and file.

To display the same computer ID again, use the existing folder for your chosen method. The following example uses the passphrase folder.

```powershell
$issuer = Join-Path $HOME "DAPRemote-issuer"
python scripts/installation_certificates.py show "$issuer"
```

## 2. Certify one phone or Watch

1. Disconnect other remotes. On the player choose **More options → Use a computer certificate** if shown, or **Set up first phone** or **Set up a new phone**. Open the trusted Remote app on the phone or Watch and choose **Connect**. If Bluetooth asks to pair, confirm only matching system codes on both screens. Contacts and calls are unnecessary.
2. Remote shows **Installation ID**. Companion closes the 60-second setup window and keeps a pending request. There is no control or music access yet. You can take time to sign. If the ID disappears, choose **Show installation ID again** in Companion and reconnect the same installation. The saved request stays valid.
3. Choose **Save certificate request** in Companion. Save `dap-installation-request.json` to local **Download**, then use USB to copy it to a fresh local folder on the computer. Keep these public files private. They contain a pseudonymous identifier. They contain no private key, approval digits, song details or Bluetooth address.
4. In the terminal, choose a **new** output filename. These examples assume the copied request is in `Downloads` on your computer. Adjust the paths for your transfer folder. Run only the command for your protection method.

**Windows account**

```powershell
$issuer = Join-Path $env:LOCALAPPDATA "DAPRemote\OfflineIssuer"
$request = Join-Path $HOME "Downloads/dap-installation-request.json"
$certificate = Join-Path $HOME "Downloads/my-remote.cer"
python scripts/windows_installation_issuer.py issue "$issuer" "$request" "$certificate"
```

**Passphrase or portable backup**

```powershell
$issuer = Join-Path $HOME "DAPRemote-issuer"  # For a backup, use the actual backup folder.
$request = Join-Path $HOME "Downloads/dap-installation-request.json"
$certificate = Join-Path $HOME "Downloads/my-remote.cer"
python scripts/installation_certificates.py issue "$issuer" "$request" "$certificate"
```

5. Enter the **32-character installation ID directly from the trusted phone or Watch screen**. This differs from the computer ID in step 1. The tool checks the request, proof and ID before unlocking the key. The passphrase method prompts you. The Windows account method uses the current sign-in. On mismatch, do not sign. Choose **Discard request** in Companion if you cannot account for it.
6. Copy `my-remote.cer` to the DX340’s **Download** folder. In Companion choose **Import installation certificate** and select that file. Companion verifies the issuer, exact pending request, public key, certificate usage and dates. **Certificate accepted** means the installation is ready for approval. It still has no access.

## 3. Approve with eight digits

1. In Companion choose **Reopen phone setup**. In Remote choose **Reconnect for approval** or **Reconnect** on Watch. If the app restarted, open setup and connect to the intended player again.
2. Check the requesting device under **Controller access → Phone request**. Type the **eight decimal digits shown by Remote**, including leading zeros, into Companion and tap **Approve**. This is separate from the Bluetooth pairing code. Decline unexpected requests. Three mismatches, cancellation or expiry close the window. Reopen setup for fresh digits without issuing another certificate.
3. Wait for the connected state on both devices. After a restart unlock each device once if necessary. Keep Bluetooth on. A fresh signed connection and signed requests are still required each time. Wi-Fi, mobile data, the signing computer and the code are unnecessary during normal use.
4. Remove the transferred request and temporary copies of public certificates from shared folders when finished. Retain the original issuer folder and its backup. Repeat sections 2 and 3 for each installation. For a second player, also perform section 1 using the existing issuer’s **show** command.

## Renew, remove or recover

- **Bluetooth paired but setup stopped.** Wait for both devices to finish system pairing. Reopen phone setup if the window closed and tap **Connect** again. Keep the successful system bond. If a fresh attempt never shows matching prompts, cancel it and check the Bluetooth status before retrying. Never approve an unfamiliar prompt.
- **Returning to a paired DX340.** Android can briefly show pairing again on a normal reconnect. Keep the existing pairing. Companion checks the installation key again. If you deliberately unpair the phone, you will need to pair, certify and approve it again. Use **Revoke access** on the player to remove an approval even when the phone is unavailable.
- **Cancelled on the phone.** Cancelling the connection hides the ID on the phone. The request stays on the player until you import a certificate or use **Discard request**. If several requests have the same filename in Downloads, use the newest file for the intended installation.
- **Expired certificate.** Check the clock. See **More options → Controller access → Show saved controllers** for validity. The default lifetime is 1,825 days, bounded by the authority expiry. To choose a shorter lifetime, append `--days 365` to the issue command. After expiry, run setup again and issue a fresh certificate. For early renewal, revoke that controller first.
- **Wrong file, old request or replacement phone.** A certificate is bound to one request and one key. Importing it again cannot restore a grant. After a reinstall or a deliberate key change, revoke that old controller, then request a new certificate. Investigate unexpected key changes first. Only one request can be pending. Discard it locally before changing installations.
- **Lost phone or Watch.** Revoke its access on every player under **More options → Controller access → Show saved controllers**. Revocation removes the certificate and approval and ends its access. Music keeps playing. It cannot erase data already saved elsewhere. There is no remote revocation service.
- **Lost issuer or forgotten passphrase.** Restore the original secured backup if possible. Previously approved certificates remain usable until expiry or revocation. If replacing a compromised issuer, stop Bluetooth remote in advanced controls and discard pending requests. Revoke that computer’s certificate entries and older entries individually. Keep your direct grants. Choose **Forget trusted computer**, confirm with your owner PIN if set, verify a new computer, and repeat certificate setup where needed. Do this on every affected player. A new issuer cannot recover or reset the owner PIN. Older Companion versions may require removing every entry before rotating a computer.
- **A removal could not be saved.** Leave control off, unpair the affected device locally and check storage before restarting. Recheck saved controllers. An older grant can remain on disk after a failed write.

The [protocol](../protocol/specification.md#offline-installation-certificates-dic1) documents what is signed. See the [lab tests](test-results/2026-12-30-installation-certificates.md) and [DX340 and Pixel 9a results](test-results/2026-12-30-physical-installation-certificates.md) for the scope of verification.
