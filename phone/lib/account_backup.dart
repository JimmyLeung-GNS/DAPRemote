// An account owns one portable key for approving new installations.
// The Windows issuer and per-installation Bluetooth keys never enter this file.
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as digest;
import 'package:cryptography/cryptography.dart';

enum RecoveryIssue implements Exception {
  configuration,
  cancelled,
  signIn,
  expired,
  invalidBackup,
  passphrase,
  conflict,
  unavailable,
  wrongSession,
  file,
}

Uint8List randomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
}

Uint8List _decode(String value, int length) {
  final data = base64.decode(value);
  if (data.length != length || base64.encode(data) != value) {
    throw RecoveryIssue.invalidBackup;
  }
  return data;
}

bool isAccountIssuer(String key) {
  try {
    return _decode(key, 32).any((e) => e != 0);
  } catch (_) {
    return false;
  }
}

bool validPassphrase(String phrase) =>
    phrase.trim().runes.length >= 16 && utf8.encode(phrase).length <= 512;

// Use an isolate so recovery work does not block the player or Bluetooth.
Future<Uint8List> _derive(String passphrase, Uint8List salt) =>
    Isolate.run(() async {
      final password = SecretKeyData(
        utf8.encode(passphrase),
        overwriteWhenDestroyed: true,
      );
      SecretKey? key;
      try {
        key = await Argon2id(
          parallelism: 1,
          memory: 19456,
          iterations: 2,
          hashLength: 32,
        ).deriveKey(secretKey: password, nonce: salt);
        return Uint8List.fromList(await key.extractBytes());
      } finally {
        password.destroy();
        key?.destroy();
      }
    });

List<int> _aad(String publicKey) =>
    ascii.encode('DAB1|Argon2id-19456-2-1|AES256GCM|$publicKey');

class AccountBackup {
  AccountBackup._(this._fields, this._grant, this._issued, this._expires);

  final Map<String, String> _fields;
  final String _grant;
  final int _issued, _expires;
  static const maxBytes = 2048;
  String get encoded =>
      jsonEncode({'format': 'DAB1', ..._fields, 'grant': _grant});

  void _checkTime(DateTime now) {
    final seconds = now.millisecondsSinceEpoch ~/ 1000;
    if (seconds < _issued || seconds >= _expires) throw RecoveryIssue.expired;
  }

  /// Reject unknown formats, cost parameters and issuer keys before prompting.
  static Future<AccountBackup> read(
    String text,
    String issuer, {
    DateTime Function() clock = DateTime.now,
  }) async {
    try {
      if (text.length > maxBytes ||
          utf8.encode(text).length > maxBytes ||
          !isAccountIssuer(issuer)) {
        throw RecoveryIssue.invalidBackup;
      }
      final fields = Map<String, String>.from(jsonDecode(text) as Map);
      if (fields.length != 6 || fields.remove('format') != 'DAB1') {
        throw RecoveryIssue.invalidBackup;
      }
      final grant = fields.remove('grant')!;
      final parts = grant.split('|');
      final timestamp = RegExp(r'^[1-9][0-9]{9}$');
      if (parts.length != 5 ||
          parts[0] != 'DAC1' ||
          !timestamp.hasMatch(parts[1]) ||
          !timestamp.hasMatch(parts[2]) ||
          parts[3] != fields['key']) {
        throw RecoveryIssue.invalidBackup;
      }
      final start = int.parse(parts[1]), end = int.parse(parts[2]);
      if (end <= start || end - start > 1825 * 86400) {
        throw RecoveryIssue.invalidBackup;
      }
      _decode(parts[3], 32);
      _decode(fields['salt']!, 16);
      _decode(fields['nonce']!, 12);
      _decode(fields['box']!, 48);
      final valid = await Ed25519().verify(
        ascii.encode(parts.take(4).join('|')),
        signature: Signature(
          _decode(parts[4], 64),
          publicKey: SimplePublicKey(
            _decode(issuer, 32),
            type: KeyPairType.ed25519,
          ),
        ),
      );
      if (!valid) throw RecoveryIssue.invalidBackup;
      return AccountBackup._(Map.unmodifiable(fields), grant, start, end)
        .._checkTime(clock());
    } on RecoveryIssue {
      rethrow;
    } catch (_) {
      throw RecoveryIssue.invalidBackup;
    }
  }

  Future<OwnerSession> unlock(
    String passphrase, {
    DateTime Function() clock = DateTime.now,
  }) async {
    _checkTime(clock());
    if (!validPassphrase(passphrase)) throw RecoveryIssue.passphrase;
    final aes = SecretKeyData(
      await _derive(passphrase, _decode(_fields['salt']!, 16)),
      overwriteWhenDestroyed: true,
    );
    List<int>? seed;
    SimpleKeyPair? owner;
    try {
      final key = _fields['key']!;
      final bytes = _decode(_fields['box']!, 48);
      seed = await AesGcm.with256bits().decrypt(
        SecretBox(
          bytes.sublist(0, 32),
          nonce: _decode(_fields['nonce']!, 12),
          mac: Mac(bytes.sublist(32)),
        ),
        secretKey: aes,
        aad: _aad(key),
      );
      owner = await Ed25519().newKeyPairFromSeed(seed);
      if (base64Encode((await owner.extractPublicKey()).bytes) != key) {
        throw RecoveryIssue.invalidBackup;
      }
      return OwnerSession._(owner, _fields, this);
    } catch (_) {
      owner?.destroy();
      throw RecoveryIssue.passphrase;
    } finally {
      seed?.fillRange(0, seed.length, 0);
      aes.destroy();
    }
  }
}

/// Short-lived, never serialized. Only the encrypted backup is exportable.
class OwnerSession {
  OwnerSession._(this._key, this._fields, this._backup);
  final SimpleKeyPair _key;
  final Map<String, String> _fields;
  AccountBackup? _backup;
  bool _closed = false;

  String get file => _receipt.encoded;
  AccountBackup get _receipt {
    if (_closed || _backup == null) throw RecoveryIssue.wrongSession;
    return _backup!;
  }

  static Future<OwnerSession> create(String passphrase) async {
    if (!validPassphrase(passphrase)) throw RecoveryIssue.passphrase;
    final salt = randomBytes(16), nonce = randomBytes(12);
    final aes = SecretKeyData(
      await _derive(passphrase, salt),
      overwriteWhenDestroyed: true,
    );
    final seed = randomBytes(32);
    SimpleKeyPair? owner;
    try {
      owner = await Ed25519().newKeyPairFromSeed(seed);
      final key = base64Encode((await owner.extractPublicKey()).bytes);
      final data = await AesGcm.with256bits().encrypt(
        seed,
        secretKey: aes,
        nonce: nonce,
        aad: _aad(key),
      );
      return OwnerSession._(owner, {
        'key': key,
        'salt': base64Encode(salt),
        'nonce': base64Encode(nonce),
        'box': base64Encode([...data.cipherText, ...data.mac.bytes]),
      }, null);
    } catch (_) {
      owner?.destroy();
      rethrow;
    } finally {
      seed.fillRange(0, seed.length, 0);
      aes.destroy();
    }
  }

  void accept(AccountBackup stored) {
    if (_closed ||
        !_fields.entries.every((e) => stored._fields[e.key] == e.value)) {
      throw RecoveryIssue.invalidBackup;
    }
    _backup = stored;
  }

  Future<String> _sign(String message) async {
    if (_closed) throw RecoveryIssue.wrongSession;
    final signature = await Ed25519().sign(
      ascii.encode(message),
      keyPair: _key,
    );
    if (_closed) throw RecoveryIssue.wrongSession;
    return base64Encode(signature.bytes);
  }

  Future<Map<String, String>> upload(
    String token, {
    bool delete = false,
  }) async {
    final text = [
      delete ? 'DAP-DELETE-1' : 'DAP-BACKUP-1',
      for (final name in ['key', 'salt', 'nonce', 'box']) _fields[name]!,
      digest.sha256.convert(ascii.encode(token)).toString(),
    ].join('|');
    return {..._fields, 'proof': await _sign(text)};
  }

  Future<String> proof(
    String binding, {
    DateTime Function() clock = DateTime.now,
  }) async {
    final receipt = _receipt.._checkTime(clock());
    try {
      final parts = binding.split('|');
      if (parts.length != 2) throw RecoveryIssue.wrongSession;
      _decode(parts[0], 32);
      _decode(parts[1], 91);
    } catch (_) {
      throw RecoveryIssue.wrongSession;
    }
    final grant = receipt._grant;
    final signature = await _sign('DAP-ACCOUNT-PAIR-1|$grant|$binding');
    return '$grant|$signature';
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _key.destroy();
  }
}
