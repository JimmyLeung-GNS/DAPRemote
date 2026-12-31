// Test peer used by account-service/check-mobile.mjs. Ephemeral data only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dx340_phone/account_backup.dart';

Future<void> main() async {
  final lines = StreamIterator(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
  );
  Future<Map<String, dynamic>> receive() async {
    if (!await lines.moveNext()) throw StateError('No test input');
    return jsonDecode(lines.current) as Map<String, dynamic>;
  }

  final challenge = await receive();
  final syntheticPhrase = base64Encode(randomBytes(32));
  final session = await OwnerSession.create(syntheticPhrase);
  try {
    stdout.writeln(jsonEncode(await session.upload(challenge['token'])));
    final stored = await receive();
    final backup = await AccountBackup.read(
      jsonEncode(stored),
      challenge['issuer'],
    );
    session.accept(backup);
    final restored = await backup.unlock(syntheticPhrase);
    try {
      final proof = await restored.proof(challenge['binding']);
      if (proof != await session.proof(challenge['binding'])) {
        throw StateError('Restore mismatch');
      }
      stdout.writeln(jsonEncode({'proof': proof}));
    } finally {
      restored.close();
    }
  } finally {
    session.close();
    await lines.cancel();
  }
}
