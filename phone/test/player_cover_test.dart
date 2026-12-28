import 'dart:async';
import 'dart:io';

import 'package:dx340_phone/choose_cover.dart';
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cover_store_test.dart' show jpg, encoded, hash;
import 'lyric_collection_test.dart' show connected, apple, mango;
import 'remote_test.dart' show FakeBridge;

class _Local extends FakeBridge {
  _Local(this.base);
  final Directory base;
  dynamic file;
  @override
  Future<dynamic> call(String method, [Json args = const {}]) async {
    if (method == 'coverCacheDirectory') return base.path;
    if (method == 'pickCoverFile') {
      calls.add((method, args));
      return file;
    }
    return super.call(method, args);
  }
}

Json _track(String source, {bool pictures = true, String song = 'Title'}) {
  final data = connected(source);
  data['state'].addAll({
    'title': song,
    'lyricsClockKey': 'd' * 64,
    'artworkKey': null,
    if (source == apple) 'appleQueueItem': '123' else 'mangoTrackKey': 'c' * 64,
  });
  data['state']['capabilities'][source == apple
          ? 'canReadCovers'
          : 'canReadMusicCovers'] =
      pictures;
  return data;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late _Local bridge;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('personal-player-');
    bridge = _Local(folder);
  });
  tearDown(() async {
    await folder.delete(recursive: true);
  });

  Future<Remote> open(Json data) async {
    final remote = Remote(bridge);
    addTearDown(() async {
      remote.dispose();
      await remote.covers.settled;
    });
    await remote.covers.start();
    remote.accept(data);
    return remote;
  }

  for (final source in [apple, mango]) {
    test(
      '$source personal Player picture is exact, private and survives restart',
      () async {
        final r = await open(_track(source));
        final png = (await preparePersonalCover(jpg))!;
        final edited = r.playerCover!;
        bridge.calls.clear();
        expect(edited.current, isNull);
        expect(r.artwork, isNull);
        expect(await r.setPersonalCover(edited, png, forSongs: true), isFalse);
        r.accept(_track(source)..['state']['position'] = 3201);
        expect(await r.setPersonalCover(edited, png), isTrue);
        expect(r.artwork, png);
        expect(r.playerCover!.current, png);
        expect(r.covers.personalCount, 1);
        expect(r.covers.length, 0);
        expect(r.covers.known('d' * 32), isEmpty);
        expect(bridge.calls, isEmpty);
        final again = await open(_track(source));
        expect(again.artwork, png);
        final portrait = again.artworkIdentity;
        expect(portrait, isNotNull);
        again.accept(_track(source)..['state']['sourceEpoch'] = 'next');
        expect(again.artwork, png);
        expect(again.artworkIdentity, isNot(portrait));
        for (final other in [
          _track(source == mango ? apple : mango),
          _track(source)..['connectionSetup']['coverScope'] = '1' * 32,
          _track(source, pictures: false),
          _track(source)..['state']['album'] = 'Other',
          _track(source)..['state']['duration'] = 58000,
          _track(source)..['state']['artist'] = 'Guest',
          _track(source, song: 'Other'),
          _track(source)..['authorized'] = false,
        ]) {
          again.accept(other);
          expect(again.artwork, isNull);
          expect(again.artworkIdentity, isNull);
        }
        again.accept(_track(source));
        expect(again.artwork, png);
        await again.enterTab(3);
        expect(again.playerCover, isNull);
        await again.enterTab(0);
        final choice = again.playerCover!;
        expect(await again.setPersonalCover(choice, null), isTrue);
        expect(again.artwork, isNull);
        expect(again.covers.personalCount, 0);
        expect((await open(_track(source))).artwork, isNull);
      },
    );

    test(
      '$source changing and restoring a recording cannot revive a held choice',
      () async {
        final r = await open(_track(source));
        final png = (await preparePersonalCover(jpg))!;
        for (final change in [
          _track(source, song: 'Other'),
          _track(source, pictures: false),
          _track(source)..['authorized'] = false,
          _track(source)..['state']['album'] = 'Encore',
          _track(source)..['state']['lyricsClockKey'] = 'f' * 64,
          _track(source)..['state']['artworkKey'] = hash,
          _track(source)..['state']['duration'] = 58002,
          _track(source)..['state']['playbackState'] = 1,
          _track(source)
            ..['state'][source == apple ? 'appleQueueItem' : 'mangoTrackKey'] =
                '3' * 64,
        ]) {
          final old = r.playerCover!;
          r.setForeground(false);
          r.accept(change);
          r.accept(_track(source));
          r.setForeground(true);
          expect(r.acceptsPersonalCover(old), isFalse);
          expect(await r.setPersonalCover(old, png), isFalse);
        }
        final old = r.playerCover!;
        await r.clearCovers();
        expect(await r.setPersonalCover(old, png), isFalse);
        final held = r.playerCover!;
        await r.enterTab(3);
        await r.enterTab(0);
        expect(await r.setPersonalCover(held, png), isFalse);
        expect(r.covers.personalCount, 0);
      },
    );

    test(
      '$source permits a cover on an identified recording with no clock sample',
      () async {
        Json withoutClock() => _track(source)
          ..['state']['lyricsClockKey'] = null
          ..['state']['position'] = -1;
        final r = await open(withoutClock());
        final png = (await preparePersonalCover(jpg))!;
        bridge.calls.clear();
        final original = r.playerCover!;
        expect(r.canShareLyrics, isFalse);
        expect(await r.setPersonalCover(original, png), isTrue);
        expect(r.artwork, png);
        for (final update in [
          withoutClock()..['state']['musicLyricsKey'] = 'c' * 64,
          withoutClock()..['state']['musicLyricsKey'] = null,
          withoutClock()..['state']['musicLyricsKey'] = 'bad',
          withoutClock()..['state']['lyricsClockKey'] = 'bad',
          withoutClock()
            ..['state']['capabilities']['canReadMusicLyrics'] = false,
          _track(source),
        ]) {
          final held = r.playerCover!;
          r.accept(update);
          if (update['state']['lyricsClockKey'] == 'd' * 64 ||
              update['state']['musicLyricsKey'] == 'c' * 64) {
            expect(r.artwork, png);
          } else {
            expect(r.artwork, isNull);
            expect(r.playerCover, isNull);
          }
          r.accept(withoutClock());
          expect(await r.setPersonalCover(held, null), isFalse);
        }
        expect(r.artwork, png);
        expect(bridge.calls, isEmpty);
        final again = await open(withoutClock());
        expect(again.artwork, png);
        final held = again.playerCover!;
        again.accept(withoutClock()..['state']['position'] = 1412);
        expect(await again.setPersonalCover(held, null), isTrue);
      },
    );

    test(
      '$source personal Player picture never replaces remote bytes or a pending reference',
      () async {
        final r = await open(_track(source));
        final png = (await preparePersonalCover(jpg))!;
        expect(await r.setPersonalCover(r.playerCover!, png), isTrue);
        final old = r.playerCover!;
        for (final change in [
          _track(source)..['state']['artworkKey'] = hash,
          _track(source)..['state']['artworkKey'] = 'bad',
          _track(source)..['state']['title'] = 'No active track',
          _track(source)..['state']['lyricsClockKey'] = 'bad',
          _track(source)..['state']['sourceEpoch'] = '',
          _track(source)..['state']['album'] = ' ',
          _track(source)..['state']['artist'] = '',
          _track(source)..['state']['duration'] = 0,
          _track(source)..['state']['playbackState'] = 1,
          _track(source)..['connectionSetup']['coverScope'] = 'bad',
          _track(source, pictures: false),
        ]) {
          r.accept(change);
          expect(r.artwork, isNull);
          expect(r.playerCover, isNull);
          expect(await r.setPersonalCover(old, null), isFalse);
        }
        final actual = _track(source)..['state']['artworkKey'] = hash;
        r.accept(actual..['artworkBase64'] = encoded);
        expect(r.artwork, jpg);
        expect(r.playerCover?.playingImage, jpg);
        expect(r.playerCover?.current, png);
        r.accept(_track(source));
        expect(r.artwork, png);
        await r.clearCovers();
        expect(r.artwork, isNull);
        expect(r.covers.personalCount, 0);
      },
    );

    test(
      '$source Keep cover refuses a changed hash, stale marker or missing metadata',
      () async {
        Json live() => _track(source)
          ..['state']['artworkKey'] = hash
          ..['artworkBase64'] = encoded;
        final r = await open(live());
        final image = (await preparePersonalCover(jpg))!;
        for (final changed in [
          live()..['state']['lyricsClockKey'] = '0' * 64,
          live()..['state']['duration'] = 58000,
          live()..['state']['title'] = 'Different',
          live()..['state']['artist'] = '',
          live()..['state']['artworkKey'] = 'd' * 64,
          live()..['state']['album'] = null,
          live()..['state']['artworkKey'] = null,
          live()..['state']['lyricsClockKey'] = null,
        ]) {
          final token = r.playerCover!;
          expect(token.playingImage, jpg);
          r.accept(changed);
          r.accept(live());
          expect(await r.setPersonalCover(token, image), isFalse);
          expect(r.covers.personalCount, 0);
        }
        final token = r.playerCover!;
        r.accept(live()..['state']['position'] = 4130);
        expect(await r.setPersonalCover(token, image), isTrue);
        expect(r.artwork, jpg);
        final again = await open(_track(source));
        expect(again.artwork, image);
        expect(again.covers.length, 0);
        expect(again.covers.known('d' * 32), isEmpty);
      },
    );

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets(
        '$platform $source keeps a verified Player picture when metadata later has none',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(370, 694);
          addTearDown(t.view.reset);
          final r = Remote(bridge);
          await t.runAsync(r.covers.start);
          await t.pumpWidget(DX340App(remote: r));
          await t.pumpAndSettle();
          final supplied = _track(source)
            ..['state']['artworkKey'] = hash
            ..['artworkBase64'] = encoded;
          r.accept(supplied);
          await t.pumpAndSettle();
          bridge.calls.clear();
          final cover = find.bySemanticsLabel('Enlarge album artwork');
          await t.tap(cover);
          await t.pumpAndSettle();
          await t.tap(find.text('Keep cover'));
          await t.pumpAndSettle();
          expect(find.text('Keep this cover?'), findsOneWidget);
          await t.tap(find.text('Cancel'));
          await t.pumpAndSettle();
          expect(r.covers.personalCount, 0);
          await t.tap(find.bySemanticsLabel('Close artwork'));
          await t.pumpAndSettle();
          await t.longPress(cover);
          await t.pumpAndSettle();
          await t.tap(find.text('Keep cover'));
          for (var i = 0; i < 150 && r.playerCover?.current == null; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await t.pump(const Duration(milliseconds: 50));
          }
          await t.pumpAndSettle();
          await t.pump(const Duration(seconds: 5));
          await t.pumpAndSettle();
          expect(r.covers.personalCount, 1);
          expect(r.artwork, jpg);
          final personal = r.playerCover!.current!;
          expect(personal, isNot(jpg));
          r.accept(_track(source));
          await t.pumpAndSettle();
          expect(r.artwork, personal);
          await t.tap(cover);
          await t.pumpAndSettle();
          expect(find.text('Manage cover'), findsOneWidget);
          await t.tap(find.text('Manage cover'));
          await t.pumpAndSettle();
          await t.tap(find.text('Remove cover'));
          for (
            var i = 0;
            i < 150 &&
                find.bySemanticsLabel('Add Player cover').evaluate().isEmpty;
            i++
          ) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await t.pump(const Duration(milliseconds: 50));
          }
          await t.pumpAndSettle();
          await t.pump(const Duration(seconds: 5));
          await t.pumpAndSettle();
          expect(find.byType(InteractiveViewer), findsNothing);
          expect(r.artwork, isNull);
          expect(r.covers.personalCount, 0);
          expect(bridge.calls, isEmpty);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );
      testWidgets(
        '$platform $source can choose, enlarge and remove a blank Player cover locally',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(375, 740);
          addTearDown(t.view.reset);
          final r = Remote(bridge);
          await t.runAsync(r.covers.start);
          await t.pumpWidget(DX340App(remote: r));
          await t.pumpAndSettle();
          r.accept(_track(source));
          await t.pumpAndSettle();
          bridge.calls.clear();
          Future<void> settle(bool Function() done) async {
            for (var i = 0; i < 150 && !done(); i++) {
              await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 10)),
              );
              await t.pump(const Duration(milliseconds: 50));
            }
            await t.pumpAndSettle();
            expect(done(), isTrue);
          }

          Future<void> tap(Finder f) async {
            await t.tap(f.hitTestable());
            await t.pumpAndSettle();
          }

          final blank = find.bySemanticsLabel('Add Player cover');
          final cover = find.bySemanticsLabel('Enlarge album artwork');
          final center = t.getCenter(blank);
          await tap(blank);
          r.accept(_track(source, song: 'Replaced under dialog'));
          await t.pumpAndSettle();
          expect(find.text('Choose image'), findsNothing);
          expect(bridge.calls, isEmpty);
          r.accept(_track(source));
          await t.pumpAndSettle();
          await tap(blank);
          expect(find.textContaining('0:58.001'), findsOneWidget);
          final input = Completer<Uint8List>();
          bridge.file = input.future;
          await tap(find.text('Choose image'));
          r.setForeground(false);
          input.complete(jpg);
          await t.pump();
          expect(find.text('Save cover'), findsNothing);
          r.setForeground(true);
          await settle(() => find.text('Save cover').evaluate().isNotEmpty);
          await tap(find.text('Save cover'));
          await settle(() => cover.evaluate().isNotEmpty);
          await t.pump(const Duration(seconds: 5));
          await t.pumpAndSettle();
          expect(r.artwork, isNotNull);
          expect(r.artworkIdentity, isNotNull);
          expect(r.playerCover?.current, isNotNull);
          expect(blank, findsNothing);
          expect(cover, findsOneWidget);
          expect(t.getCenter(cover), center);
          await tap(cover);
          expect(find.byType(InteractiveViewer), findsOneWidget);
          await tap(find.bySemanticsLabel('Close artwork'));
          await t.longPress(cover);
          await t.pumpAndSettle();
          await tap(find.text('Remove cover'));
          await settle(() => blank.evaluate().isNotEmpty);
          await t.pump(const Duration(seconds: 5));
          await t.pumpAndSettle();
          expect(t.getCenter(blank), center);
          expect(bridge.calls.map((e) => e.$1), ['pickCoverFile']);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }
  }
}
