import 'dart:async';
import 'dart:io';

import 'package:dx340_phone/lyric_store.dart';
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/lyrics_sheet.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'lyric_collection_test.dart'
    show connected, player, mango, apple, collection, entry, recording;
import 'remote_test.dart' show FakeBridge;

class _Files extends FakeBridge {
  _Files(this.source);
  final String source;
  Completer<Uint8List?>? chooser;
  String fileIssue = 'LYRICS_UNAVAILABLE';
  String? playerText;
  @override
  Future<dynamic> call(String method, [Json args = const {}]) async {
    calls.add((method, args));
    if (method == 'lyrics') {
      if (playerText == null) return {'code': fileIssue};
      return {
        'key': args['key'],
        'format': 'music-lrc',
        'excerpt': false,
        'text': playerText,
      };
    }
    if (method == 'snapshot') return connected(source);
    if (method == 'pickLyricsCollection') {
      return (chooser = Completer<Uint8List?>()).future;
    }
    return null;
  }
}

Future<void> tap(WidgetTester tester, String name) async {
  if (find.text(name).evaluate().isEmpty &&
      name.startsWith('Lyric collection')) {
    await tester.scrollUntilVisible(
      find.text(name),
      275,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 8,
    );
    await tester.pumpAndSettle();
  }
  final target = find.text(name).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> until(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 150 && target.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
  expect(target, findsWidgets);
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final source in [mango, apple]) {
      final action = source == mango
          ? 'Lyric collection · Mango Player'
          : 'Lyric collection · Apple Music';
      Json song(String name, String id) {
        final track = connected(source);
        track['stateSampleId'] = name;
        track['stateAgeMs'] = 0;
        track['state'].addAll({
          'title': name,
          'lyricsClockKey': id * 64,
          'musicLyricsKey': id * 64,
          'position': 1100,
          if (source == apple) 'lyricsKey': id * 64,
        });
        return track;
      }

      Future<(_Files, Remote, LyricStore)> reader(
        WidgetTester t,
        List<Json> entries, {
        bool phoneFirst = false,
        String? playerText,
        String issue = 'LYRICS_UNAVAILABLE',
      }) async {
        final dir = Directory.systemTemp.createTempSync('reader-collection-');
        addTearDown(() => dir.deleteSync(recursive: true));
        final store = (await t.runAsync(() async {
          final store = LyricStore(() async => dir.path);
          if (entries.isEmpty) return store;
          final plan = await LyricCollection.prepare(
            collection(entries),
            player,
            source,
          );
          expect(
            await store.installCollection(plan!, includeArtists: true),
            isTrue,
          );
          if (phoneFirst) {
            expect(await store.setCollectionFirst(plan.id, true), isTrue);
          }
          return store;
        }))!;
        final bridge = _Files(source)
          ..fileIssue = issue
          ..playerText = playerText;
        final r = Remote(bridge, savedLyrics: store)
          ..accept(song(recording.title, '5'));
        addTearDown(r.dispose);
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showTrackLyrics(
                    context,
                    r,
                    r.lyricViewKey,
                    platform == TargetPlatform.iOS,
                  ),
                  child: const Text('Read'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('Read'));
        await t.pump();
        return (bridge, r, store);
      }

      Future<void> openComparison(WidgetTester t) async {
        await t.tap(find.byTooltip('Lyrics options'));
        await t.pumpAndSettle();
        await tap(t, 'Compare phone lyrics');
      }

      testWidgets(
        '$platform $source checks one exact phone copy, restores the player and saves only on request',
        (t) async {
          final (bridge, r, store) = await reader(t, [
            entry(),
          ], playerText: '[00:01]Player marker');
          await until(t, find.text('Player marker'));
          final original = r.lyrics;
          await openComparison(t);
          await until(t, find.text('Preview phone lyrics'));
          expect(find.textContaining('1 timed line'), findsOneWidget);
          expect(find.textContaining('2 timed lines'), findsOneWidget);
          await tap(t, 'Preview phone lyrics');
          expect(find.text('First marker'), findsOneWidget);
          expect(find.text('Player marker'), findsNothing);
          expect(r.lyrics, same(original));
          expect(await t.runAsync(store.count), 0);
          await t.tap(find.byTooltip('Return to original lyrics'));
          await t.pumpAndSettle();
          expect(find.text('Player marker'), findsOneWidget);
          expect(find.text('First marker'), findsNothing);
          await openComparison(t);
          await until(t, find.text('Preview phone lyrics'));
          await tap(t, 'Preview phone lyrics');
          await t.tap(find.byTooltip('Save offline'));
          await until(t, find.byTooltip('Saved offline'));
          expect(await t.runAsync(store.count), 1);
          expect(
            await t.runAsync(
              () => store.collectionFirst(
                LyricCollection.identity(player, source)!,
              ),
            ),
            isFalse,
          );
          expect(find.byTooltip('Return to original lyrics'), findsNothing);
          await t.tap(find.byTooltip('Close lyrics'));
          await t.pumpAndSettle();
          await t.tap(find.text('Read'));
          await t.pump();
          await until(t, find.text('First marker'));
          await openComparison(t);
          await until(
            t,
            find.text('Both copies have the same words and timing.'),
          );
          expect(find.text('Preview phone lyrics'), findsNothing);
          expect(bridge.calls.where((c) => c.$1 == 'lyrics').map((c) => c.$2), [
            {'key': '5' * 64, 'musicFile': true},
          ]);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source keeps a rounded or different recording out of comparison and follows the next song',
        (t) async {
          final (bridge, r, store) = await reader(t, [
            entry({'durationMs': 58000}),
            entry({'album': 'Another album'}),
            entry({'title': 'Next'}),
          ], playerText: '[00:01]Player marker');
          await until(t, find.text('Player marker'));
          await openComparison(t);
          await until(t, find.text('No exact match in this collection.'));
          expect(find.text('Preview phone lyrics'), findsNothing);
          bridge.playerText = null;
          final next = song('Next', '6');
          r.accept(next);
          await t.pump();
          expect(find.text('No exact match in this collection.'), findsNothing);
          await t.pump(const Duration(milliseconds: 400));
          r.accept(next);
          await t.pump(const Duration(milliseconds: 350));
          await until(t, find.text('First marker'));
          expect(find.text('Open current lyrics'), findsNothing);
          expect(find.text('Player marker'), findsNothing);
          expect(await t.runAsync(store.count), 0);
          expect(bridge.calls.where((c) => c.$1 == 'lyrics').map((c) => c.$2), [
            for (final id in ['5', '6']) {'key': id * 64, 'musicFile': true},
          ]);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source phone-first follows the next exact song and checks the player on a miss',
        (t) async {
          final (bridge, r, store) = await reader(t, [
            entry(),
            entry({
              'title': 'Next',
              'lrc': '[00:01]Next cue\n[00:02]Next line',
            }),
          ], phoneFirst: true);
          await until(t, find.text('First marker'));
          final missing = source == apple
              ? 'No offline lyrics yet'
              : 'No lyrics from the player';
          for (final (sample, old, wanted) in [
            (song('Next', '6'), 'First marker', 'Next cue'),
            (song('Absent', '7'), 'Next cue', missing),
            (song(recording.title, '8'), missing, 'First marker'),
          ]) {
            r.accept(sample);
            await t.pump();
            expect(find.text(old), findsNothing);
            await t.pump(const Duration(milliseconds: 400));
            r.accept(sample);
            await t.pump(const Duration(milliseconds: 350));
            await until(t, find.text(wanted));
            expect(find.text('Open current lyrics'), findsNothing);
          }
          expect(bridge.calls.where((e) => e.$1 == 'lyrics').map((e) => e.$2), [
            {'key': '7' * 64, 'musicFile': true},
          ]);
          expect(await t.runAsync(store.count), 0);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source switches collection lyrics on rollover and clears them on a miss',
        (t) async {
          final (bridge, r, store) = await reader(t, [
            entry(),
            entry({
              'title': 'Next',
              'lrc': '[00:01]New cue\n[00:02]New marker',
            }),
          ]);
          await until(t, find.text('First marker'));
          expect(find.textContaining('Offline collection'), findsWidgets);
          final next = song('Next', '6');
          final absent = source == apple
              ? 'No offline lyrics yet'
              : 'No lyrics from the player';
          for (final (sample, previous, expected) in [
            (next, 'First marker', 'New cue'),
            (song('Absent', '7'), 'New cue', absent),
            (song(recording.title, '8'), absent, 'First marker'),
          ]) {
            r.accept(sample);
            await t.pump();
            expect(find.text(previous), findsNothing);
            await t.pump(const Duration(milliseconds: 400));
            r.accept(sample);
            await t.pump(const Duration(milliseconds: 350));
            await until(t, find.text(expected));
            expect(find.text('Open current lyrics'), findsNothing);
          }
          expect(bridge.calls.where((e) => e.$1 == 'lyrics').map((e) => e.$2), [
            for (final id in ['5', '6', '7', '8'])
              {'key': id * 64, 'musicFile': true},
          ]);
          expect(await t.runAsync(store.count), 0);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source only previews another album after choosing one',
        (t) async {
          final (bridge, r, store) = await reader(t, [
            entry({'album': 'Alternate concert', 'durationMs': 64057}),
            entry({'album': 'Another performer', 'artist': 'Elsewhere'}),
          ]);
          await until(t, find.text('Other recordings on this phone'));
          expect(find.text('Other recordings found'), findsWidgets);
          expect(find.text('No offline lyrics yet'), findsNothing);
          expect(find.text('First marker'), findsNothing);
          expect(find.text('Alternate concert'), findsNothing);
          await tap(t, 'Other recordings on this phone');
          expect(find.text('Another performer'), findsNothing);
          expect(find.textContaining('Album #1'), findsWidgets);
          expect(find.text('1:04.057'), findsOneWidget);
          await t.tap(find.text('Alternate concert'));
          await t.pump();
          await until(t, find.text('First marker'));
          expect(find.textContaining('Other recording'), findsWidgets);
          expect(await t.runAsync(store.count), 0);
          final next = song('Next', '6');
          r.accept(next);
          await t.pump();
          expect(find.text('First marker'), findsNothing);
          await t.pump(const Duration(milliseconds: 400));
          r.accept(next);
          await t.pump(const Duration(milliseconds: 350));
          await until(
            t,
            find.text(
              source == apple
                  ? 'No offline lyrics yet'
                  : 'No lyrics from the player',
            ),
          );
          expect(find.text('Other recordings on this phone'), findsNothing);
          expect(bridge.calls.where((e) => e.$1 == 'lyrics').map((e) => e.$2), [
            for (final id in ['5', '6']) {'key': id * 64, 'musicFile': true},
          ]);
          expect(await t.runAsync(store.count), 0);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source can search local tags explicitly without changing the current artist',
        (t) async {
          final (bridge, r, store) = await reader(t, [
            entry({'title': '合図', 'artist': '別名', 'album': '実験'}),
            entry({
              'title': '合図',
              'artist': 'Another artist',
              'album': 'Elsewhere',
            }),
          ]);
          await until(t, find.text('Search offline collection'));
          expect(find.text('First marker'), findsNothing);
          await tap(t, 'Search offline collection');
          Future<void> change(String label, String value) async {
            final field = find.byKey(ValueKey(label));
            await t.ensureVisible(field);
            await t.enterText(field, value);
            await t.pump();
          }

          // The progress indicator animates until the file isolate returns.
          // Let the real read complete before waiting for animations to settle.
          Future<void> choose(String label) async {
            final target = find.text(label);
            await t.ensureVisible(target);
            await t.pumpAndSettle();
            await t.tap(target);
            await t.pump();
          }

          await change('Title in file', '合図');
          await choose('Search this phone');
          await until(t, find.textContaining('No match in this collection'));
          await change('Artist in file', '別名');
          await choose('Search this phone');
          await until(t, find.text('実験'));
          expect(find.textContaining('合図 · 別名'), findsOneWidget);
          expect(find.text('Elsewhere'), findsNothing);
          expect(find.text('First marker'), findsNothing);
          await choose('実験');
          await until(t, find.text('First marker'));
          expect(find.textContaining('Other recording'), findsWidgets);
          expect(r.lyricSong.artist, recording.artist);
          expect(r.lyricSong.title, recording.title);
          expect(bridge.calls.where((e) => e.$1 == 'lyrics'), hasLength(1));
          expect(await t.runAsync(store.count), 0);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source a change of capitalization requires review and never auto-saves',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(375, 690);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.view.resetPhysicalSize);
          final (bridge, r, store) = await reader(t, [
            entry({'title': 'SIGNAL', 'album': 'Studio'}),
            entry({
              'title': 'signal',
              'album': 'Acoustic',
              'artist': 'Another artist',
            }),
            entry({'title': 'Signal (Live)', 'album': 'Tour'}),
          ], phoneFirst: true);
          await until(t, find.text('Review similar titles'));
          expect(r.hasCaseMatches, isTrue);
          expect(r.hasTitleMatches, isFalse);
          expect(find.textContaining('Another artist'), findsNothing);
          expect(find.text('First marker'), findsNothing);
          expect(r.lyrics?['collection'], isNull);
          await t.ensureVisible(find.text('Review similar titles'));
          await t.pumpAndSettle();
          await t.tap(find.text('Review similar titles'));
          await t.pump();
          await until(t, find.text('Studio'));
          expect(find.textContaining('SIGNAL · Test artist'), findsOneWidget);
          expect(
            find.textContaining('signal · Another artist'),
            findsOneWidget,
          );
          expect(find.text('Tour'), findsNothing);
          expect(find.text('First marker'), findsNothing);
          await t.ensureVisible(find.text('Studio'));
          await t.pumpAndSettle();
          await t.tap(find.text('Studio'));
          await t.pump();
          await until(t, find.text('First marker'));
          expect(r.lyricSong.title, recording.title);
          expect(await t.runAsync(store.count), 0);
          final calls = bridge.calls.where((e) => e.$1 == 'lyrics');
          expect(calls, hasLength(1));
          expect(calls.single.$2['musicFile'], isTrue);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source searches the current title across artists only on request',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(375, 690);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.view.resetPhysicalSize);
          final (bridge, r, store) = await reader(t, [
            entry({'artist': '別名', 'album': 'Live show'}),
            entry({
              'artist': 'Another artist',
              'album': 'Other recording',
              'lrc': '[00:01]Wrong artist',
            }),
            entry({
              'title': 'Signal (Live)',
              'artist': '別名',
              'album': 'Different title',
            }),
          ]);
          await until(t, find.text('Review title matches'));
          expect(find.text('Same title, different artist'), findsOneWidget);
          expect(find.text('No offline lyrics yet'), findsNothing);
          expect(r.otherEditions, isEmpty);
          expect(find.textContaining('別名'), findsNothing);
          expect(find.text('Live show'), findsNothing);
          expect(find.text('First marker'), findsNothing);
          await t.tap(find.text('Review title matches'));
          await t.pump();
          await until(t, find.text('Live show'));
          expect(find.textContaining('別名'), findsWidgets);
          expect(find.textContaining('Another artist'), findsWidgets);
          expect(find.text('Different title'), findsNothing);
          expect(find.text('First marker'), findsNothing);
          expect(find.text('Wrong artist'), findsNothing);
          expect(find.textContaining('Check the artist'), findsWidgets);
          await tap(t, 'Change title or artist');
          final byTitle = find.text('Search by title only');
          expect(byTitle, findsOneWidget);
          await t.ensureVisible(byTitle);
          await t.pumpAndSettle();
          await t.tap(byTitle);
          await t.pump();
          await until(t, find.text('Live show'));
          await t.ensureVisible(find.text('Live show'));
          await t.pumpAndSettle();
          await t.tap(find.text('Live show'));
          await t.pump();
          await until(t, find.text('First marker'));
          expect(find.textContaining('Other recording'), findsWidgets);
          expect(find.text('Wrong artist'), findsNothing);
          expect(r.lyricSong.artist, recording.artist);
          expect(await t.runAsync(store.count), 0);
          expect(bridge.calls.where((e) => e.$1 == 'lyrics'), hasLength(1));
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source opens a collection from a miss without leaving Lyrics or retrying the player',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(375, 800);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.view.resetPhysicalSize);
          final (pick, r, store) = await reader(t, []);
          await until(t, find.text('Import lyric collection'));
          expect(find.textContaining('0:58.001'), findsOneWidget);
          await tap(t, 'Import lyric collection');
          await until(t, find.text('Choose file'));
          await tap(t, 'Choose file');
          r.setForeground(false);
          pick.chooser!.complete(
            collection([
              entry(),
              entry({'album': 'Alternate', 'lrc': '[00:01]Not this recording'}),
              entry({'title': 'Next', 'lrc': '[00:01]Following marker'}),
            ]),
          );
          await t.pump();
          expect(find.text('Save collection'), findsNothing);
          r.setForeground(true);
          await until(t, find.text('Save collection'));
          expect(find.textContaining('Save 3 recordings?'), findsOneWidget);
          await tap(t, 'Save collection');
          await until(t, find.text('First marker'));
          expect(find.text('Not this recording'), findsNothing);
          expect(pick.calls.where((e) => e.$1 == 'lyrics').map((e) => e.$2), [
            {'key': '5' * 64, 'musicFile': true},
          ]);
          expect(
            await t.runAsync(
              () => store.collectionCount(
                LyricCollection.identity(player, source)!,
              ),
            ),
            3,
          );
          expect(await t.runAsync(store.count), 0);
          final next = song('Next', '6');
          r.accept(next);
          await t.pump();
          expect(find.text('First marker'), findsNothing);
          await t.pump(const Duration(milliseconds: 400));
          r.accept(next);
          await t.pump(const Duration(milliseconds: 350));
          await until(t, find.text('Following marker'));
          expect(find.text('Open current lyrics'), findsNothing);
          expect(
            pick.calls.where((e) => e.$1 == 'pickLyricsCollection'),
            hasLength(1),
          );
          expect(pick.calls.where((e) => e.$1 == 'lyrics').map((e) => e.$2), [
            {'key': '5' * 64, 'musicFile': true},
            {'key': '6' * 64, 'musicFile': true},
          ]);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source existing collection can add this missing track with no deletion or priority change',
        (t) async {
          final (pick, r, store) = await reader(t, [
            entry({'title': 'Old song'}),
          ], phoneFirst: true);
          await until(t, find.text('Add to collection'));
          expect(find.text('Search offline collection'), findsOneWidget);
          await tap(t, 'Add to collection');
          await until(t, find.text('Choose file'));
          expect(find.text('Remove collection'), findsNothing);
          await tap(t, 'Choose file');
          pick.chooser!.complete(collection([entry()]));
          await until(t, find.text('Add new only'));
          await tap(t, 'Add new only');
          await until(t, find.text('First marker'));
          final id = LyricCollection.identity(player, source)!;
          expect(await t.runAsync(() => store.collectionCount(id)), 2);
          expect(await t.runAsync(() => store.collectionFirst(id)), isTrue);
          expect(r.lyrics?['collection'], isTrue);
          expect(pick.calls.where((e) => e.$1 == 'lyrics'), hasLength(1));
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source a changed track before returning from Files cancels the whole import',
        (t) async {
          final (pick, r, store) = await reader(t, []);
          await until(t, find.text('Import lyric collection'));
          await tap(t, 'Import lyric collection');
          await until(t, find.text('Choose file'));
          await tap(t, 'Choose file');
          r.setForeground(false);
          r.accept(song('Changed', '6'));
          r.accept(song(recording.title, '5'));
          r.setForeground(true);
          pick.chooser!.complete(collection([entry()]));
          await t.pumpAndSettle();
          expect(find.text('Save collection'), findsNothing);
          expect(find.text('First marker'), findsNothing);
          expect(
            await t.runAsync(
              () => store.collectionCount(
                LyricCollection.identity(player, source)!,
              ),
            ),
            0,
          );
          expect(pick.calls.where((e) => e.$1 == 'lyrics'), hasLength(1));
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source rollover retires an unconfirmed import and reads the next recording',
        (t) async {
          final (pick, r, store) = await reader(t, []);
          await until(t, find.text('Import lyric collection'));
          await tap(t, 'Import lyric collection');
          await until(t, find.text('Choose file'));
          await tap(t, 'Choose file');
          r.setForeground(false);
          pick.chooser!.complete(collection([entry()]));
          await t.pump();
          r.setForeground(true);
          await until(t, find.text('Save collection'));
          final next = song('Another title', '6');
          r.accept(next);
          await t.pumpAndSettle();
          expect(find.text('Save collection'), findsNothing);
          expect(find.text('First marker'), findsNothing);
          await t.pump(const Duration(milliseconds: 400));
          r.accept(next);
          await t.pump(const Duration(milliseconds: 350));
          await until(t, find.text('Import lyric collection'));
          expect(find.text('Open current lyrics'), findsNothing);
          expect(pick.calls.where((e) => e.$1 == 'lyrics').map((e) => e.$2), [
            {'key': '5' * 64, 'musicFile': true},
            {'key': '6' * 64, 'musicFile': true},
          ]);
          expect(
            pick.calls.where((e) => e.$1 == 'pickLyricsCollection'),
            hasLength(1),
          );
          expect(
            await t.runAsync(
              () => store.collectionCount(
                LyricCollection.identity(player, source)!,
              ),
            ),
            0,
          );
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source a timed out player read never offers to mask the failure with a collection',
        (t) async {
          final (pick, _, _) = await reader(t, [], issue: 'SOURCE_TIMEOUT');
          await until(t, find.text('Lyrics check timed out'));
          expect(find.text('Import lyric collection'), findsNothing);
          expect(find.text('Add to collection'), findsNothing);
          expect(pick.chooser, isNull);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source collection requires a review after local file selection',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(375, 720);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.view.resetPhysicalSize);
          final dir = Directory.systemTemp.createTempSync('collection-ui-');
          addTearDown(() => dir.deleteSync(recursive: true));
          final store = LyricStore(() async => dir.path);
          final pick = _Files(source);
          final remote = Remote(pick, savedLyrics: store);
          await t.pumpWidget(DX340App(remote: remote));
          await t.pumpAndSettle();
          await tap(t, 'Setup');
          expect(remote.lyricCollectionScope, isNotNull);
          await tap(t, action);
          await until(t, find.text('Choose file'));
          await tap(t, 'Cancel');
          expect(pick.chooser, isNull);
          Future<void> choose() async {
            await tap(t, action);
            await until(t, find.text('Choose file'));
            await tap(t, 'Choose file');
            remote.setForeground(false);
            pick.chooser!.complete(
              collection([
                entry(),
                entry({'title': 'Rejected', 'album': ''}),
              ]),
            );
            await t.pump();
            expect(dir.listSync(), isEmpty);
            remote.setForeground(true);
            await until(t, find.text('Save collection'));
            expect(find.textContaining('Skipped 1'), findsOneWidget);
          }

          await choose();
          await tap(t, 'Cancel');
          expect(dir.listSync(), isEmpty);
          await choose();
          expect(dir.listSync(), isEmpty);
          await tap(t, 'Save collection');
          await until(t, find.textContaining('1 recording saved for'));
          final id = LyricCollection.identity(player, source)!;
          expect(await t.runAsync(() => store.collectionCount(id)), 1);
          expect(
            (await t.runAsync(
              () => store.fromCollection(recording, player, source),
            ))?.document.timed,
            isTrue,
          );
          await tap(t, action);
          await until(t, find.text('Remove collection'));
          await tap(t, 'Keep');
          expect(dir.listSync(), isNotEmpty);
          expect(await t.runAsync(() => store.collectionFirst(id)), isFalse);
          await tap(t, action);
          await until(t, find.text('Use phone first'));
          await tap(t, 'Use phone first');
          await until(t, find.textContaining('Phone collection first'));
          expect(await t.runAsync(() => store.collectionFirst(id)), isTrue);
          await tap(t, action);
          await until(t, find.text('Use player first'));
          await tap(t, 'Use player first');
          await until(t, find.textContaining('Player file first'));
          expect(await t.runAsync(() => store.collectionFirst(id)), isFalse);
          await tap(t, action);
          await until(t, find.text('Remove collection'));
          await tap(t, 'Remove collection');
          await until(t, find.textContaining('Collection removed for'));
          expect(dir.listSync(), isEmpty);
          expect(
            pick.calls.where(
              (e) =>
                  {'lyrics', 'lookupLyrics', 'browse', 'play'}.contains(e.$1),
            ),
            isEmpty,
          );
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );
      testWidgets(
        '$platform $source adds only missing songs or updates changed files by choice',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(320, 580);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.view.resetPhysicalSize);
          final dir = Directory.systemTemp.createTempSync(
            'collection-update-ui-',
          );
          addTearDown(() => dir.deleteSync(recursive: true));
          final id = LyricCollection.identity(player, source)!;
          final store = (await t.runAsync(() async {
            final store = LyricStore(() async => dir.path);
            final initial = await LyricCollection.prepare(
              collection([entry()]),
              player,
              source,
            );
            expect(
              await store.installCollection(initial!, includeArtists: true),
              isTrue,
            );
            expect(await store.setCollectionFirst(id, true), isTrue);
            return store;
          }))!;
          final pick = _Files(source);
          final remote = Remote(pick, savedLyrics: store);
          await t.pumpWidget(DX340App(remote: remote));
          await t.pumpAndSettle();
          await tap(t, 'Setup');
          Future<void> more() async {
            await tap(t, action);
            await until(t, find.text('Add or update'));
            await tap(t, 'Add or update');
            await until(t, find.text('Choose file'));
            await tap(t, 'Choose file');
            pick.chooser!.complete(
              collection([
                entry({'lrc': '[00:01.00]Updated line'}),
                entry({'title': 'Second song'}),
                entry({'title': 'Invalid', 'lrc': 'missing timing'}),
              ]),
            );
          }

          Future<String?> text() async => (await t.runAsync(
            () => store.fromCollection(recording, player, source),
          ))?.document.lines.first.text;
          await more();
          await until(t, find.text('Add new only'));
          expect(find.textContaining('1 new'), findsOneWidget);
          expect(find.textContaining('1 changed'), findsOneWidget);
          expect(find.textContaining('Skipped 1'), findsOneWidget);
          await tap(t, 'Cancel');
          expect(await t.runAsync(() => store.collectionCount(id)), 1);
          await more();
          await until(t, find.text('Add new only'));
          await tap(t, 'Add new only');
          await until(t, find.textContaining('2 recordings saved for'));
          expect(await text(), 'First marker');
          expect(await t.runAsync(() => store.collectionFirst(id)), isTrue);
          await more();
          await until(t, find.text('Update changed'));
          expect(find.text('Add new only'), findsNothing);
          await tap(t, 'Update changed');
          await until(t, find.textContaining('Updated 1'));
          expect(await text(), 'Updated line');
          expect(await t.runAsync(() => store.collectionCount(id)), 2);
          await more();
          await until(t, find.textContaining('No new or changed recordings.'));
          expect(find.text('Update changed'), findsNothing);
          expect(await t.runAsync(() => store.collectionFirst(id)), isTrue);
          expect(
            pick.calls.where(
              (e) =>
                  {'lyrics', 'lookupLyrics', 'browse', 'play'}.contains(e.$1),
            ),
            isEmpty,
          );
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );

      testWidgets(
        '$platform $source cannot write an import for another authorization',
        (t) async {
          final dir = Directory.systemTemp.createTempSync(
            'collection-interrupt-',
          );
          addTearDown(() => dir.deleteSync(recursive: true));
          final store = LyricStore(() async => dir.path);
          final pick = _Files(source);
          final r = Remote(pick, savedLyrics: store);
          await t.pumpWidget(DX340App(remote: r));
          await t.pumpAndSettle();
          await tap(t, 'Setup');
          await tap(t, action);
          await until(t, find.text('Choose file'));
          await tap(t, 'Choose file');
          r.accept(connected(source)..['authorized'] = false);
          r.accept(connected(source));
          pick.chooser!.complete(collection([entry()]));
          await t.pumpAndSettle();
          expect(find.text('Save collection'), findsNothing);
          expect(find.textContaining('Nothing imported.'), findsOneWidget);
          expect(dir.listSync(), isEmpty);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }
  }
}
