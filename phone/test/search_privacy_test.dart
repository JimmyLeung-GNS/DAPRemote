import 'dart:async';
import 'dart:io';
import 'package:dx340_phone/lyric_lookup.dart';
import 'package:dx340_phone/lyric_sources.dart';
import 'package:dx340_phone/lyrics.dart';
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'diagnostics_test.dart' show ReportBridge;

const song = SongQuery('Private title', 'Example', 'Album', 90000);
const empty = (status: 200, retryAfter: null, data: '[]');

void main() {
  test(
    'block survives cold restart, changing it never sends a request',
    () async {
      final dir = await Directory.systemTemp.createTemp('search-privacy');
      addTearDown(() => dir.delete(recursive: true));
      final requests = <Uri>[];
      LyricLookup reopen() => LyricLookup(
        privacyDirectory: () async => dir.path,
        request: (uri) async {
          requests.add(uri);
          return empty;
        },
      );
      final first = reopen();
      await expectLater(first.search(song), throwsA(isA<LookupFailure>()));
      await first.updatePrivacy();
      expect(first.privacy, SearchPrivacy.manual);
      final writing = first.updatePrivacy(block: true);
      await expectLater(first.search(song), throwsA(isA<LookupFailure>()));
      await writing;
      expect(first.privacy, SearchPrivacy.blocked);
      final second = reopen();
      await second.updatePrivacy();
      expect(second.privacy, SearchPrivacy.blocked);
      await expectLater(second.search(song), throwsA(isA<LookupFailure>()));
      await second.updatePrivacy(block: false);
      final third = reopen();
      await third.updatePrivacy();
      expect(third.privacy, SearchPrivacy.manual);
      expect(requests, isEmpty);
      await third.search(song);
      expect(requests.single.queryParameters, {
        'track_name': song.title,
        'artist_name': song.artist,
      });
      expect(await dir.list().isEmpty, isTrue);
    },
  );

  test('unavailable, locked and unreadable preferences fail closed', () async {
    final dir = await Directory.systemTemp.createTemp('search-privacy');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/unavailable').create();
    String? path;
    var requests = 0;
    final lookup = LyricLookup(
      privacyDirectory: () async => path,
      request: (_) async {
        requests++;
        return empty;
      },
    );
    for (path in [null, '', file.path]) {
      await lookup.updatePrivacy();
      expect(lookup.privacy, SearchPrivacy.unavailable);
      await expectLater(lookup.search(song), throwsA(isA<LookupFailure>()));
    }
    await lookup.updatePrivacy(block: true);
    expect(lookup.privacy, SearchPrivacy.unavailable);
    path = dir.path;
    await lookup.updatePrivacy();
    expect(lookup.privacy, SearchPrivacy.blocked);
    await expectLater(lookup.search(song), throwsA(isA<LookupFailure>()));
    final reopened = LyricLookup(privacyDirectory: () async => dir.path);
    await reopened.updatePrivacy();
    expect(reopened.privacy, SearchPrivacy.blocked);
    expect(requests, 0);
  });

  test(
    'blocking cancels pending results and prevents further requests',
    () async {
      final reply =
          Completer<({int status, String? retryAfter, String data})>();
      var calls = 0;
      final lookup = LyricLookup(
        request: (_) {
          calls++;
          return reply.future;
        },
      );
      final pending = lookup.search(song);
      await lookup.updatePrivacy(block: true);
      reply.complete(empty);
      await expectLater(pending, throwsA(isA<LookupFailure>()));
      await expectLater(lookup.search(song), throwsA(isA<LookupFailure>()));
      expect(calls, 1);
    },
  );

  testWidgets(
    'blocked form hides search fields but preserves offline imports',
    (tester) async {
      final lookup = LyricLookup();
      await lookup.updatePrivacy(block: true);
      Widget form(bool importing) => MaterialApp(
        home: Scaffold(
          body: LyricSources(
            song: song,
            importing: importing,
            current: () => true,
            lookup: lookup,
            onSelect: (_) {},
            pickFile: () {},
            versions: null,
            onVersions: (_) {},
          ),
        ),
      );
      await tester.pumpWidget(form(false));
      expect(find.text('Online lyric search is off'), findsOneWidget);
      expect(find.text('Search LRCLIB'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(form(true));
      expect(find.text('Open LRC or TXT file'), findsOneWidget);
    },
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform Setup changes search privacy without Bluetooth or export',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final bridge = ReportBridge();
        final remote = Remote(bridge);
        await tester.pumpWidget(DX340App(remote: remote));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Setup').last);
        await tester.pumpAndSettle();
        bridge.calls.clear();
        Future<void> choose(String label) async {
          final target = find.text(label).hitTestable();
          await tester.scrollUntilVisible(target, 100);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await choose('Privacy');
        await choose('Block online lyric searches');
        expect(remote.lyricLookup.privacy, SearchPrivacy.blocked);
        await choose('Allow manual lyric searches');
        expect(remote.lyricLookup.privacy, SearchPrivacy.manual);
        expect(bridge.calls, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}
