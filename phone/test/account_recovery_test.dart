import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';
import 'package:dx340_phone/account_backup.dart';
import 'package:dx340_phone/account_recovery.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connection_setup_test.dart' show ConnectionBridge, setupSnapshot;

const _pass = 'test fixture for a local session only';

class Fixture {
  late final SimpleKeyPair _signer;
  late final RecoveryConfig config;
  final calls = <String>[];
  final files = <String>[];
  final accounts = <String, Map<String, String>>{};
  final seenStates = <String>{};
  String user = 'apple';
  String? bad;
  int exchanges = 0;
  Uri? browser;
  DateTime now = DateTime.now();

  Future<void> init() async {
    _signer = await Ed25519().newKeyPair();
    config = RecoveryConfig(
      client: 'test-mobile',
      issuer: 'https://login.example.invalid/',
      audience: 'https://recovery.example.invalid',
      accountIssuer: base64Encode((await _signer.extractPublicKey()).bytes),
    );
    addTearDown(_signer.destroy);
  }

  RecoveryClient get client =>
      RecoveryClient(config, native, send: send, clock: () => now);

  Future<dynamic> native(String method, Json args) async {
    calls.add(method);
    switch (method) {
      case 'openAccountSignIn':
        expect(args.keys, ['url']);
        final url = browser = Uri.parse(args['url'] as String);
        expect(url.origin, 'https://login.example.invalid');
        expect(url.path, '/authorize');
        expect(url.queryParameters['code_challenge_method'], 'S256');
        expect(url.queryParameters.containsKey('code_verifier'), isFalse);
        final state = url.queryParameters['state']!;
        expect(seenStates.add(state), isTrue);
        const redirect = RecoveryConfig.callback;
        final response = '$redirect?state=$state&code=temporary';
        return switch (bad) {
          'state' => '$redirect?state=bad&code=temporary',
          'host' => '${redirect}other?state=$state&code=temporary',
          'issuer' => '$response&iss=other',
          'duplicate' => '$response&code=other',
          'fragment' => '$response#token',
          'cancel' => null,
          _ => response,
        };
      case 'openAccountBackup':
        return files.single;
      case 'saveAccountBackup':
        expect(args.keys, ['backup']);
        files.add(args['backup'] as String);
        return true;
      case 'cancelAccountSignIn':
        return null;
      default:
        throw StateError('Unexpected method');
    }
  }

  Future<RecoveryReply> send(
    String method,
    Uri url, {
    String? bearer,
    Map<String, String>? body,
  }) async {
    expect(jsonEncode(body).contains(_pass), isFalse);
    if (url.host == 'login.example.invalid') {
      exchanges++;
      expect(url.path, '/oauth/token');
      expect(method, 'POST');
      expect(bearer, isNull);
      final verifier = body!['code_verifier']!;
      expect(verifier.length, 64);
      expect(
        base64UrlEncode(
          hash.sha256.convert(ascii.encode(verifier)).bytes,
        ).replaceAll('=', ''),
        browser!.queryParameters['code_challenge'],
      );
      return (
        status: 200,
        data: <String, dynamic>{
          'token_type': 'Bearer',
          'access_token': 'test.$user.token',
        },
      );
    }
    expect(url.toString(), 'https://recovery.example.invalid/v1/owner');
    expect(bearer, 'test.$user.token');
    if (bad == 'server') return (status: 503, data: <String, dynamic>{});
    if (method == 'GET') {
      if (!accounts.containsKey(user)) {
        return (status: 404, data: <String, dynamic>{'error': 'no_backup'});
      }
      return (status: 200, data: accounts[user]!);
    }
    final values = body!;
    expect(
      values.keys,
      unorderedEquals(['key', 'salt', 'nonce', 'box', 'proof']),
    );
    final key = values['key']!;
    final text = [
      method == 'DELETE' ? 'DAP-DELETE-1' : 'DAP-BACKUP-1',
      key,
      values['salt'],
      values['nonce'],
      values['box'],
      hash.sha256.convert(ascii.encode(bearer!)).toString(),
    ].join('|');
    expect(
      await Ed25519().verify(
        ascii.encode(text),
        signature: Signature(
          base64Decode(values['proof']!),
          publicKey: SimplePublicKey(
            base64Decode(key),
            type: KeyPairType.ed25519,
          ),
        ),
      ),
      isTrue,
    );
    if (method == 'DELETE') {
      accounts.remove(user);
      return (status: 200, data: <String, dynamic>{'removed': true});
    }
    if (accounts.containsKey(user)) {
      return (status: 409, data: <String, dynamic>{});
    }
    final start = now.millisecondsSinceEpoch ~/ 1000;
    final record = 'DAC1|$start|${start + 86400}|$key';
    final sig = await Ed25519().sign(ascii.encode(record), keyPair: _signer);
    final stored = Map.of(values)..remove('proof');
    stored['format'] = 'DAB1';
    stored['grant'] = '$record|${base64Encode(sig.bytes)}';
    accounts[user] = stored;
    return (status: 200, data: stored);
  }

  Future<OwnerSession> owner() async {
    final session = client;
    final login = await session.signIn();
    expect(login.existing, isNull);
    final owner = await OwnerSession.create(_pass);
    await login.save(owner);
    await session.saveFile(owner);
    login.close();
    session.close();
    addTearDown(owner.close);
    return owner;
  }
}

void main() {
  late Fixture fake;
  setUp(() async {
    fake = Fixture();
    await fake.init();
  });
  test(
    'no provider means no browser, backup access or network request',
    () async {
      final disabled = RecoveryClient(
        const RecoveryConfig(
          issuer: '',
          client: '',
          audience: '',
          accountIssuer: '',
        ),
        fake.native,
        send: fake.send,
      );
      expect(disabled.config.available, isFalse);
      await expectLater(
        disabled.signIn(),
        throwsA(RecoveryIssue.configuration),
      );
      await expectLater(
        disabled.openFile(),
        throwsA(RecoveryIssue.configuration),
      );
      expect(fake.calls, isEmpty);
      expect(fake.exchanges, 0);
      for (final issuer in [
        'http://login.example.invalid/',
        'https://user@login.example.invalid/',
        'https://login.example.invalid/extra',
      ]) {
        expect(
          RecoveryConfig(
            issuer: issuer,
            client: fake.config.client,
            audience: fake.config.audience,
            accountIssuer: fake.config.accountIssuer,
          ).available,
          isFalse,
        );
      }
    },
  );

  test(
    'reject changed callback state, origin, duplicates and cancellation before exchange',
    () async {
      final api = fake.client;
      for (final mode in [
        'state',
        'host',
        'issuer',
        'duplicate',
        'fragment',
        'cancel',
      ]) {
        fake.bad = mode;
        await expectLater(
          api.signIn(),
          throwsA(
            mode == 'cancel' ? RecoveryIssue.cancelled : RecoveryIssue.signIn,
          ),
        );
      }
      expect(fake.exchanges, 0);
      fake.bad = 'server';
      await expectLater(api.signIn(), throwsA(RecoveryIssue.unavailable));
      expect(fake.exchanges, 1);
      expect(fake.accounts, isEmpty);
      api.close();
    },
  );

  test(
    'cancel during a pending browser session never redeems a callback',
    () async {
      final pending = Completer<String>();
      final client = RecoveryClient(fake.config, (method, args) async {
        if (method == 'cancelAccountSignIn') return null;
        return pending.future;
      }, send: fake.send);
      final login = client.signIn();
      await expectLater(client.signIn(), throwsA(RecoveryIssue.cancelled));
      client.close();
      pending.complete('${RecoveryConfig.callback}?code=ignored');
      await expectLater(login, throwsA(RecoveryIssue.cancelled));
      expect(fake.exchanges, 0);
    },
  );

  test(
    'local file and cloud unlock the same signing key across explicit provider choices',
    () async {
      final owner = await fake.owner();
      final file = fake.files.single;
      expect(file, isNot(contains(_pass)));
      expect(file, isNot(contains('token')));
      expect(file.length, lessThan(AccountBackup.maxBytes));
      final binding =
          '${base64Encode(randomBytes(32))}|${base64Encode(randomBytes(91))}';
      final proof = await owner.proof(binding);
      final blob = jsonDecode(file) as Map;
      final message = 'DAP-ACCOUNT-PAIR-1|${blob['grant']}|$binding';
      final signature = Signature(
        base64Decode(proof.split('|').last),
        publicKey: SimplePublicKey(
          base64Decode(blob['key']),
          type: KeyPairType.ed25519,
        ),
      );
      expect(
        await Ed25519().verify(ascii.encode(message), signature: signature),
        isTrue,
      );
      expect(
        await Ed25519().verify(
          ascii.encode('${message}x'),
          signature: signature,
        ),
        isFalse,
      );
      owner.close();
      await expectLater(
        owner.proof(binding),
        throwsA(RecoveryIssue.wrongSession),
      );

      final api = fake.client;
      final saved = await api.openFile();
      final portable = await saved.unlock(_pass);
      addTearDown(portable.close);
      expect(await portable.proof(binding), proof);
      expect(fake.exchanges, 1, reason: 'File restore is offline');
      final apple = await api.signIn();
      final restored = await apple.existing!.unlock(_pass);
      addTearDown(restored.close);
      expect(await restored.proof(binding), proof);
      await expectLater(apple.save(restored), throwsA(RecoveryIssue.conflict));
      apple.close();

      fake.user = 'google';
      final google = await api.signIn();
      expect(google.existing, isNull);
      await google.save(portable);
      expect(fake.accounts['apple']!['key'], fake.accounts['google']!['key']);
      await google.remove(portable);
      expect(fake.accounts.keys, ['apple']);
      expect(fake.files.single, file);
      api.close();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'corrupt, expired, oversized and wrong-phrase backups cannot authorize',
    () async {
      await fake.owner();
      final api = fake.client;
      final saved = await api.openFile();
      await expectLater(
        saved.unlock('different recovery passphrase'),
        throwsA(RecoveryIssue.passphrase),
      );
      final blob = Map<String, String>.from(jsonDecode(fake.files.single));
      for (final bad in [
        'x' * 2049,
        'not json',
        jsonEncode({...blob, 'private': 'blocked'}),
        jsonEncode({...blob, 'key': base64Encode(randomBytes(32))}),
        jsonEncode({...blob, 'grant': "${blob['grant']}."}),
        jsonEncode({...blob, 'format': 'DAB2'}),
      ]) {
        await expectLater(
          AccountBackup.read(bad, fake.config.accountIssuer),
          throwsA(RecoveryIssue.invalidBackup),
        );
      }
      final modified = await AccountBackup.read(
        jsonEncode({...blob, 'box': base64Encode(randomBytes(48))}),
        fake.config.accountIssuer,
      );
      await expectLater(
        modified.unlock(_pass),
        throwsA(RecoveryIssue.passphrase),
      );
      fake.now = fake.now.add(const Duration(days: 1));
      await expectLater(api.openFile(), throwsA(RecoveryIssue.expired));
      api.close();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'Remote sends a single challenge proof, then drops the unlocked session',
    () async {
      final owner = await fake.owner();
      final bridge = _PairBridge();
      final remote = Remote(bridge, recoveryConfig: fake.config);
      addTearDown(remote.dispose);
      await remote.connectPlayer(apple: true, account: owner);
      expect(bridge.args['connectPlayer'], {'account': true});
      final binding =
          '${base64Encode(randomBytes(32))}|${base64Encode(randomBytes(91))}';
      final pending = setupSnapshot('approval');
      pending['connectionSetup']['accountBinding'] = binding;
      remote.accept(pending);
      remote.accept(pending);
      await bridge.delivered.future.timeout(const Duration(seconds: 3));
      await Future<void>.delayed(Duration.zero);
      expect(bridge.calls.where((e) => e == 'authorizeAccount'), hasLength(1));
      expect(
        bridge.args['authorizeAccount']!.keys,
        unorderedEquals(['binding', 'proof']),
      );
      expect(remote.connectionSetup.containsKey('accountBinding'), isFalse);
      expect(remote.authorized, isFalse);
      await expectLater(
        owner.proof(binding),
        throwsA(RecoveryIssue.wrongSession),
      );
      remote.accept(setupSnapshot('connected'));
      expect(remote.authorized, isTrue);
    },
  );

  test(
    'disconnect cancels a pending approval before a delayed challenge',
    () async {
      final owner = await fake.owner();
      final bridge = _PairBridge();
      final remote = Remote(bridge, recoveryConfig: fake.config);
      addTearDown(remote.dispose);
      await remote.connectPlayer(apple: false, account: owner);
      await remote.cancelConnection();
      final pending = setupSnapshot('approval');
      pending['connectionSetup']['accountBinding'] = 'stale';
      remote.accept(pending);
      expect(bridge.calls, isNot(contains('authorizeAccount')));
      await expectLater(
        owner.proof('stale'),
        throwsA(RecoveryIssue.wrongSession),
      );
    },
  );
}

class _PairBridge extends ConnectionBridge {
  final args = <String, Json>{};
  final delivered = Completer<void>();
  @override
  Future<dynamic> call(String method, [Json fields = const {}]) async {
    args[method] = fields;
    if (method == 'authorizeAccount') {
      calls.add(method);
      delivered.complete();
      return true;
    }
    return super.call(method, fields);
  }
}
