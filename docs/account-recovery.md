# Pair a phone without a computer

**Local development · phone build 43.** Build 42 used the original setup. Build 43 adds a separate, optional path for iPhone and Android. It is off in unconfigured builds. There is no live account service for this project yet. Tests use local synthetic identities and disposable data.

For normal offline setup on either phone, use [Add phone](connection-guide.md#first-setup). Enter your PIN on the player and compare the eight digits. Android also checks app verification over Bluetooth. Use sign-in or file recovery when you want to carry a separate owner key to another phone. Neither method resets a player PIN or silently authorizes a phone.

## First phone

1. In Remote, tap **More options → Sign in**. Choose Apple or Google in the system browser on the configured provider’s page. Return to Remote.
2. Pick a recovery passphrase of at least 16 characters. Use a password manager and choose a strong, unique phrase. Select **Save encrypted backup**. Keep the phrase separate from any backup file. A provider password reset cannot unlock the backup.
3. For an offline copy, choose **Save backup file**. Choose your location in Files, including an available cloud drive if you want one. The file ends in `.dapbackup`. The phrase and the player PIN never belong in this file.
4. On a new player enable phone control in Companion and choose **Set owner PIN** once. Keep this PIN on the player. For a player that already has a trusted computer, a pending certificate or saved approvals, the [existing witness rule](direct-approval.md#set-the-owner-pin-once) still applies to creating its first PIN. It needs the previously certified Android phone. Leave existing approvals in place.
5. Disconnect active remotes, then choose **More options → Add a signed-in phone** in Companion. Enter your PIN there and tap **Connect** on the phone within one minute. Choose the player if asked. Confirm only matching system Bluetooth codes. Compare the eight digits in both apps and tap **Codes match** on the player only if all eight match.
6. Future control uses the saved approval over Bluetooth. No browser, account refresh, computer or player internet connection is needed for ordinary use. Each additional installation needs the same local approval. Watch retains its existing setup.

## A different phone

- With internet, **Sign in** with the same provider and account. Enter your recovery passphrase on the phone and finish the player approval.
- Without internet, choose **More options → Restore from backup**, open your saved file, unlock it locally and follow the same player approval steps. Download cloud-only files in advance.
- To use another account, sign in to that new, empty account, select **Use an existing backup file** and unlock a file you already saved. Confirm **Unlock and save to account**. This copies the encrypted backup to the account you chose. Matching email addresses never link accounts automatically. Remote refuses to overwrite a different backup.
- **More options** also contains [computer setup](offline-installation-certificates.md). Ordinary [Android approval](direct-approval.md) starts with **Add phone**. Keep your original Windows issuer and its recovery copy where they are. Remote cannot convert a Windows issuer or device key into an account backup.

## Loss, expiry and removal

Revoke a lost phone in **More options → Controller access** on the player. Anyone with the backup and passphrase still needs a fresh on-player PIN entry and code confirmation to add a phone. A different account key cannot replace an existing account approval. On a replacement installation with an old binding at the same Bluetooth address, existing identity checks still apply. Review the prior entry on the player before making any change. Never erase bonding or app data to retry a login.

In **Setup → Privacy → Manage account backup**, sign in and unlock to export another file or remove that account’s copy. Removal needs a separate confirmation. Existing files, copies at other providers and approved devices are unaffected. Removing the last copy or losing the phrase can prevent recovery. A file has a signed receipt valid for up to 1,825 days. Sign in again and export a current copy before expiry. Existing Bluetooth approvals have independent local lifetimes.

## What leaves the phone

- The configured provider handles authentication using the system browser. The service checks a short-lived, scoped access token. It indexes the encrypted record by the hash of issuer and subject. It stores an account public key, random salt, nonce and authenticated ciphertext. It can see request times and network addresses. The record is pseudonymous, not anonymous.
- The encrypted payload is a randomly generated Ed25519 owner seed. The phone derives the encryption key locally with Argon2id, 19 MiB, two passes, parallelism one, then uses AES-256-GCM with the account public key and format bound as additional data. An exposed file allows offline passphrase guesses. Use a strong phrase. Files uses your chosen storage provider and its own privacy and retention rules.
- The player gets a signed public receipt, an owner signature over its fresh challenge and the installation public key, and a separate signed Bluetooth request. It receives no login token, account email, seed or recovery phrase. The protocol identifies possession of the account key and the installation key. It makes no publisher-attestation claim. Check the phone and compare every digit before confirming.
- The Windows signing key, device-specific private keys, Bluetooth identifiers, music, lyrics, saved playlists and cover pictures are excluded from account storage. Device authentication remains independent of LRCLIB search settings.

## Local development

Use the existing Flutter 3.41.4 toolchain. Node 24 or later is needed only for the optional backup service. Run the synthetic service tests with `npm ci --ignore-scripts` then `npm test` in `account-service`. The tests use ephemeral keys, an in-memory database and a temporary loopback port. The phone tests are `flutter test --no-pub --concurrency=1 test/account_recovery_test.dart test/account_setup_test.dart test/connection_setup_test.dart`. Run Swift package tests in `apple` and Android unit tests in `android`. Follow the shared Mac launcher rules where applicable.

The sign-in target is a single native client on a hosted provider supporting Apple and Google. The browser uses authorization code with PKCE S256, a per-attempt state and the exact callback `org.dx340.remote.account://signin/complete`. Use a token endpoint accepting JSON at `/oauth/token`, a browser endpoint at `/authorize`, an RS256 issuer key set at `/.well-known/jwks.json` and the API scope `manage:recovery`. The service checks issuer, audience, authorized client, subject, scope, issue time, expiration and signature. Configure the provider to present both choices and keep the subject stable. The API does not merge identities by email.

| Public build input | Purpose |
| --- | --- |
| `DAP_ISSUER` | Provider HTTPS origin with trailing slash |
| `DAP_CLIENT` | Public native client ID |
| `DAP_AUDIENCE` | Backup service HTTPS origin without trailing slash, also the API audience |
| `DAP_ACCOUNT_ISSUER` | Standard base64 of the service Ed25519 public key, exactly 32 decoded bytes |
| Companion `-PdapAccountIssuer` | Same public verification key as the phone |

Flutter accepts these as public Dart defines. With just the public verification key, Restore from backup works locally. Default Android builds omit the login activity and its browser link. Gradle adds the callback manifest only when all four public inputs are present and nonempty. When checking a configured release with scripts/check_android_privacy.py, pass --account-sign-in to require the exact callback. The default check rejects an exported callback. No private material belongs in build settings. Companion has no account network client. Both platforms reject an incompatible setup mode, stale challenge or missing service configuration. The production service is outside local testing. Its entry point expects the first three public inputs, a separately managed dedicated signing key at `DAP_SIGNER_FILE` and a private directory at `DAP_STORAGE`, both outside the project. It binds only to loopback. A future operator needs HTTPS termination, bounded rates and request sizes, no authorization or payload logs, issuer key management and rotation, retention and data-deletion procedures, and live provider and device acceptance before enabling this path. Do not run it against real accounts during local testing.

References include [OAuth for native apps](https://www.rfc-editor.org/rfc/rfc8252), [Auth0’s native PKCE flow](https://auth0.com/docs/get-started/authentication-and-authorization-flow/authorization-code-flow-with-pkce/call-your-api-using-the-authorization-code-flow-with-pkce), [Apple web authentication](https://developer.apple.com/documentation/authenticationservices/aswebauthenticationsession), [Android document selection](https://developer.android.com/training/data-storage/shared/documents-files) and [OWASP’s Argon2id guidance](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html).
