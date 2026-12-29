import 'dart:async';
import 'dart:io';
import 'package:dx340_phone/choose_cover.dart';
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apple_library_test.dart' show apple, frame;
import 'cover_store_test.dart' show jpg, variant, player, other, hash, encoded;
import 'music_covers_test.dart' show response;
import 'remote_test.dart' show FakeBridge;
import 'apple_queue_test.dart' show appleQueue;
import 'mango_queue_test.dart' show markedQueue;
import 'queue_covers_test.dart' as queue_data show page;

class _Files extends FakeBridge {
  _Files(this.folder);
  final Directory folder;
  dynamic choice;
  @override
  Future<dynamic> call(String method, [Json args = const {}]) async {
    if (method == 'coverCacheDirectory') return folder.path;
    if (method == 'pickCoverFile') {
      calls.add((method, args));
      return choice;
    }
    return super.call(method, args);
  }
}

Json _testPage(
  String source, {
  String revision = '1',
  String? scope,
  bool picture = false,
}) {
  if (source == 'Music') {
    final data = response(images: picture, player: scope);
    data['library']['collectionId'] = '1' * 64;
    data['library']['items'][0]['id'] = 'mango-ui:music:visit-$revision';
    return data;
  }
  final item = frame(
    section: source,
    revision: revision,
    hasCover: picture,
    count: 3,
  );
  item['scopeSource'] = Remote.appleMusic;
  item['scopeEpoch'] = 'live-${Remote.appleMusic}';
  return apple(frame: item, scope: scope);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late _Files b;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('personal-art-');
    b = _Files(dir);
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  Future<Remote> boot(Json data) async {
    final r = Remote(b);
    addTearDown(() async {
      r.dispose();
      await r.covers.settled;
    });
    await r.covers.start();
    r.accept(data);
    await r.enterTab(1);
    return r;
  }

  Json folders({String revision = '1', String? player, int handle = 0}) {
    final page = response(images: false, folders: true, player: player);
    page['library']['collectionId'] = revision * 64;
    page['library']['items'][0]['id'] = 'music:folder:$handle';
    return page;
  }

  Json tracks({
    int handle = 0,
    bool pictures = false,
    bool subfolder = false,
    String? player,
    String title = 'Folder 0',
  }) {
    final page = response(images: pictures, folders: subfolder, player: player);
    page['library'].addAll({
      'title': title,
      'parent': 'music:folder:$handle',
      'requestedParent': 'music:folder:$handle',
      'collectionId': '2' * 64,
    });
    return page;
  }

  Future<void> enter(Remote r, Json child) async {
    await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
    r.accept(child);
  }

  test(
    'a folder belongs only to that row until the explicit song option is chosen',
    () async {
      final r = await boot(folders());
      final png = (await preparePersonalCover(jpg))!;
      final first = r.personalTarget(r.libraryRows.first)!;
      expect(first.isFolder, isTrue);
      expect(first.forSongs, isFalse);
      expect(await r.setPersonalCover(first, png), isTrue);
      await enter(r, tracks());
      expect(r.thumbnail(r.libraryRows.first), isNull);
      final again = await boot(folders(handle: 4));
      final target = again.personalTarget(again.libraryRows.first)!;
      expect(target.current, png);
      expect(target.forSongs, isFalse);
      expect(
        await again.setPersonalCover(target, target.current, forSongs: true),
        isTrue,
      );
      expect(again.covers.personalCount, 1);
      expect(again.covers.length, 0);
      await enter(again, tracks(handle: 4));
      for (final row in again.libraryRows) {
        expect(again.thumbnail(row), png);
        final file = again.personalTarget(row)!;
        expect(file.isFolder, isFalse);
        expect(file.current, isNull);
        expect(file.inherited, isTrue);
        expect(
          await again.setPersonalCover(file, png, forSongs: true),
          isFalse,
        );
      }
      expect(again.covers.personalCount, 1);
      final back = await boot(folders(handle: 5));
      final current = back.personalTarget(back.libraryRows.first)!;
      expect(current.forSongs, isTrue);
      await enter(back, tracks(handle: 5));
      expect(back.thumbnail(back.libraryRows.last), png);
      final change = await boot(folders());
      final edit = change.personalTarget(change.libraryRows.first)!;
      expect(
        await change.setPersonalCover(edit, edit.current, forSongs: false),
        isTrue,
      );
      final justFolder = await boot(folders());
      expect(justFolder.thumbnail(justFolder.libraryRows.first), png);
      await enter(justFolder, tracks());
      expect(justFolder.thumbnail(justFolder.libraryRows.first), isNull);
    },
  );

  test(
    'no folder inheritance on a wrong parent, source, listing or older handle',
    () async {
      final r = await boot(folders());
      final png = (await preparePersonalCover(jpg))!;
      expect(
        await r.setPersonalCover(
          r.personalTarget(r.libraryRows.first)!,
          png,
          forSongs: true,
        ),
        isTrue,
      );
      for (final pages in [
        (folders(revision: '3'), tracks()),
        (folders(), tracks(subfolder: true)),
        (folders(), tracks(handle: 4)),
        (folders(), tracks(title: 'Another')),
        (folders(player: other), tracks(player: other)),
        (folders(), tracks()..['library']['invalidated'] = true),
        (
          folders(),
          tracks()..['state']['capabilities']['canReadMusicCovers'] = false,
        ),
      ]) {
        final other = await boot(pages.$1);
        await enter(other, pages.$2);
        for (final row in other.libraryRows) {
          expect(other.thumbnail(row), isNull);
        }
      }
      final raw = await boot(tracks());
      expect(raw.thumbnail(raw.libraryRows.first), isNull);
      final songs = await boot(_testPage('Songs'));
      final choice = songs.personalTarget(songs.libraryRows.first)!;
      expect(choice.isFolder, isFalse);
      expect(
        await songs.setPersonalCover(choice, png, forSongs: true),
        isFalse,
      );
    },
  );

  test(
    'provider references and individual choices win over a shared folder',
    () async {
      final r = await boot(folders());
      final png = (await preparePersonalCover(jpg))!;
      expect(
        await r.setPersonalCover(
          r.personalTarget(r.libraryRows.first)!,
          png,
          forSongs: true,
        ),
        isTrue,
      );
      await enter(r, tracks()..['library']['items'][2]['thumbKey'] = '7' * 64);
      expect(r.thumbnail(r.libraryRows.last), isNull);
      final song = r.personalTarget(r.libraryRows.first)!;
      expect(song.inherited, isTrue);
      expect(await r.setPersonalCover(song, png), isTrue);
      expect(r.personalTarget(r.libraryRows.first)!.inherited, isFalse);
      expect(r.covers.personalCount, 2);
      final fromSource = await boot(folders());
      await enter(fromSource, tracks(pictures: true));
      expect(fromSource.thumbnail(fromSource.libraryRows.first), jpg);
      expect(fromSource.thumbnail(fromSource.libraryRows.last), png);
      expect(fromSource.covers.personalCount, 2);
      final remove = await boot(folders());
      expect(
        await remove.setPersonalCover(
          remove.personalTarget(remove.libraryRows.first)!,
          null,
        ),
        isTrue,
      );
      await enter(remove, tracks());
      expect(remove.covers.personalCount, 1);
      expect(remove.thumbnail(remove.libraryRows.last), isNull);
      await remove.clearCovers();
      expect(remove.covers.personalCount, 0);
    },
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform can opt in to song placeholders from a Music folder, then undo',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(360, 680);
        addTearDown(t.view.reset);
        final r = Remote(b);
        await t.runAsync(r.covers.start);
        await t.pumpWidget(DX340App(remote: r));
        await t.pumpAndSettle();
        r.accept(folders());
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('tab-1')).hitTestable().last);
        await t.pumpAndSettle();
        final label = find.text('Folder 0').first;
        final row = r.libraryRows.first;
        final before = t.getCenter(label);
        b.calls.clear();
        b.choice = jpg;
        Future<void> until(String message) async {
          for (
            var i = 0;
            i < 150 && find.text(message).evaluate().isEmpty;
            i++
          ) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 8)),
            );
            await t.pump(const Duration(milliseconds: 40));
          }
          await t.pumpAndSettle();
          expect(find.text(message), findsOneWidget);
        }

        Future<void> press(String text) async {
          final f = find.text(text).hitTestable().last;
          expect(f, findsOneWidget);
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await t.longPress(label);
        await t.pumpAndSettle();
        await press('Choose image');
        await until('Use this cover?');
        const option = 'Also use for songs without a cover in this folder';
        expect(find.text(option), findsOneWidget);
        expect(r.personalTarget(row)!.forSongs, isFalse);
        await press(option);
        await press('Save cover');
        await until('Cover saved on this phone.');
        expect(r.personalTarget(row)!.forSongs, isTrue);
        expect(t.getCenter(label), before);
        await t.pump(const Duration(seconds: 6));
        await t.pumpAndSettle();
        await t.longPress(label);
        await t.pumpAndSettle();
        await press(option);
        await press('Save changes');
        await until('Cover saved on this phone.');
        expect(r.personalTarget(row)!.forSongs, isFalse);
        expect(r.covers.personalCount, 1);
        expect(b.calls.map((v) => v.$1), ['pickCoverFile']);
        await t.pump(const Duration(seconds: 6));
        await t.pumpWidget(const SizedBox());
        await t.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }

  for (final section in ['Playlists', 'Albums']) {
    test(
      'a personal $section header stays with the opened collection, never borrowed by its tracks',
      () async {
        final r = await boot(_testPage(section));
        final first = r.libraryRows.first;
        final png = (await preparePersonalCover(jpg))!;
        expect(await r.setPersonalCover(r.personalTarget(first)!, png), isTrue);
        final same = await boot(_testPage(section, revision: 'fresh'));
        b.calls.clear();
        expect(same.thumbnail(same.libraryRows.first), png);
        await same.activateRow(same.listIdentity!, 0, same.libraryRows.first);
        final data = frame(section: '', revision: 'opened', count: 5)
          ..['scopeSource'] = Remote.appleMusic
          ..['scopeEpoch'] = 'live-${Remote.appleMusic}'
          ..['requestedParent'] = b.calls.single.$2['parent']
          ..['collectionId'] = 'album-or-playlist';
        if (section == 'Albums') data['albumTracks'] = true;
        same.accept(apple(frame: data));
        expect(same.collectionCover, png);
        expect(same.thumbnail(same.libraryRows.first), isNull);
        expect(same.artwork, isNull);
        same.accept(apple(frame: {...data, 'thumbKey': hash}));
        expect(same.collectionCover, isNull);
        same.accept(
          apple(frame: {...data, 'thumbKey': hash, 'thumb': encoded}),
        );
        expect(same.collectionCover, jpg);
        expect(b.calls.map((e) => e.$1), ['browse']);
        same.accept(apple(frame: {...data, 'title': 'Another album'}));
        expect(same.collectionCover, isNull);
      },
    );
  }
  test('decode one small offline preview, stripping image metadata', () async {
    final a = await preparePersonalCover(jpg);
    expect(a, isNotNull);
    expect(a!.length, lessThan(48 * 1024));
    expect(ByteData.sublistView(a).getUint32(16), 96);
    expect(ByteData.sublistView(a).getUint32(20), 96);
    final withComment = variant(42);
    expect(await preparePersonalCover(withComment), a);
    expect(await preparePersonalCover(a), isNotNull);
    for (final invalid in [
      Uint8List(0),
      Uint8List(8192),
      Uint8List(8 * 1024 * 1024 + 1),
      Uint8List.fromList(jpg.take(40).toList()),
    ]) {
      expect(await preparePersonalCover(invalid), isNull);
    }
  });
  test(
    'Saving a personal cover finishes its view before an immediate restart',
    () async {
      final r = await boot(_testPage('Playlists'));
      final image = (await preparePersonalCover(jpg))!;
      final selected = r.personalTarget(r.libraryRows.first)!;
      expect(await r.setPersonalCover(selected, image), isTrue);
      // Do not drain a second queue here. The save receipt must suffice.
      final files = dir.listSync().map((f) => f.uri.pathSegments.last).toList();
      expect(files, contains('cover-views-v1.json'));
      expect(files.where((name) => name.endsWith('.tmp')), isEmpty);
      final next = await boot(_testPage('Playlists', revision: '2'));
      expect(next.thumbnail(next.libraryRows.first), image);
      await next.clearCovers();
      await r.covers.settled;
      expect(dir.listSync(), isEmpty);
    },
  );

  for (final section in ['Music', 'Playlists', 'Songs', 'Artists', 'Albums']) {
    test(
      '$section reopens a personal thumbnail for only the exact row and never sends it to the player',
      () async {
        final r = await boot(_testPage(section));
        final item = r.libraryRows.first;
        final selected = r.personalTarget(item)!;
        final image = (await preparePersonalCover(jpg))!;
        expect(await r.setPersonalCover(selected, jpg), isFalse);
        expect(await r.setPersonalCover(selected, image), isTrue);
        expect(r.thumbnail(item), image);
        expect(r.thumbnail(r.libraryRows[1]), isNull);
        expect(r.covers.known(player), isEmpty);
        expect(r.covers.length, 0);
        expect(r.covers.personalCount, 1);
        expect(r.covers.hasCovers, isTrue);
        expect(r.artwork, isNull);
        expect(await r.setPersonalCover(selected, null), isFalse);
        final file = dir.listSync().whereType<File>().singleWhere(
          (f) => f.path.endsWith('.dximg'),
        );
        expect(file.uri.pathSegments.last, isNot(contains(selected.title)));
        expect(file.uri.pathSegments.last, isNot(contains(player)));
        expect(await file.length(), image.length + 32);
        final next = await boot(_testPage(section, revision: '2'));
        expect(next.thumbnail(next.libraryRows[0]), image);
        expect(next.thumbnail(next.libraryRows[1]), isNull);
        expect(next.thumbnail({...next.libraryRows[0]}), isNull);
        final title = _testPage(section, revision: '3');
        title['library']['items'][0]['title'] = section == 'Music'
            ? 'Moved.flac'
            : 'New title';
        next.accept(title);
        expect(next.thumbnail(next.libraryRows.first), isNull);
        final otherPlayer = await boot(_testPage(section, scope: other));
        expect(otherPlayer.thumbnail(otherPlayer.libraryRows.first), isNull);
        final moved = _testPage(section, revision: '4');
        if (section == 'Music') {
          moved['library']['collectionId'] = '3' * 64;
        } else {
          for (final row in moved['library']['items']) {
            row['position'] += 2;
          }
        }
        final changed = await boot(moved);
        expect(changed.thumbnail(changed.libraryRows.first), isNull);
        final restored = await boot(_testPage(section, revision: '5'));
        final choice = restored.personalTarget(restored.libraryRows.first)!;
        expect(choice.current, image);
        expect(await restored.setPersonalCover(choice, null), isTrue);
        expect(restored.covers.personalCount, 0);
        expect(restored.thumbnail(restored.libraryRows.first), isNull);
        expect(
          b.calls.where((e) => ['command', 'browse', 'lyrics'].contains(e.$1)),
          isEmpty,
        );
        final again = await boot(_testPage(section));
        expect(again.covers.personalCount, 0);
      },
    );

    test(
      '$section cancels stale choices and gives real covers priority',
      () async {
        final image = (await preparePersonalCover(jpg))!;
        final r = await boot(_testPage(section));
        final old = r.personalTarget(r.libraryRows.first)!;
        r.setForeground(false);
        expect(await r.setPersonalCover(old, image), isFalse);
        r.setForeground(true);
        expect(r.acceptsPersonalCover(old), isTrue);
        r.accept(_testPage(section, scope: other));
        r.accept(_testPage(section, revision: '2'));
        expect(await r.setPersonalCover(old, image), isFalse);
        final next = r.personalTarget(r.libraryRows.first)!;
        expect(await r.setPersonalCover(next, image), isTrue);
        final fresh = await boot(_testPage(section, picture: true));
        expect(fresh.thumbnail(fresh.libraryRows.first), jpg);
        expect(fresh.personalTarget(fresh.libraryRows.first), isNull);
        await fresh.clearCovers();
        expect(fresh.covers.personalCount, 0);
        expect(dir.listSync(), isEmpty);
        final reset = await boot(_testPage(section));
        expect(reset.thumbnail(reset.libraryRows.first), isNull);
      },
    );
  }

  test(
    'a selected cover does not migrate between rows when disk contents change',
    () async {
      final r = await boot(_testPage('Songs'));
      final image = (await preparePersonalCover(jpg))!;
      await r.setPersonalCover(r.personalTarget(r.libraryRows[0])!, image);
      Iterable<File> pictures() => dir.listSync().whereType<File>().where(
        (f) => f.path.endsWith('.dximg'),
      );
      await r.covers.settled;
      final one = pictures().single;
      await r.setPersonalCover(r.personalTarget(r.libraryRows[1])!, image);
      await r.covers.settled;
      final two = pictures().singleWhere((f) => f.path != one.path);
      await one.copy(two.path);
      final reopened = await boot(_testPage('Songs'));
      expect(reopened.thumbnail(reopened.libraryRows[0]), image);
      expect(reopened.thumbnail(reopened.libraryRows[1]), isNull);
      expect(reopened.covers.personalCount, 1);
      await reopened.clearCovers();
      expect(dir.listSync(), isEmpty);
    },
  );

  Json holding({
    bool arrived = true,
    bool changed = false,
    bool pending = false,
  }) {
    final event = _testPage('Songs', revision: pending ? 'before' : 'after');
    if (!pending) event['library']['viewRevision'] = 'before';
    event['mutationPending'] = pending;
    event['state'].addAll({
      'artist': 'Artist',
      'album': 'Fresh',
      'title': changed ? 'Track 2' : 'Track 1',
      'playbackState': 3,
      'playing': true,
      'duration': 170012,
      if (!pending) 'lyricsKey': (changed ? 'e' : 'b') * 64,
      if (arrived) 'artworkKey': hash,
    });
    if (arrived) event['artworkBase64'] = encoded;
    return event;
  }

  Future<Json> playingRow(Remote r) async {
    r.accept(_testPage('Songs', revision: 'before'));
    await r.enterTab(1);
    final row = r.libraryRows[1];
    await r.activateRow(r.listIdentity!, 1, row);
    r.accept(holding(pending: true, arrived: false));
    r.accept(holding());
    expect(r.thumbnail(row), jpg);
    return row;
  }

  test(
    'a verified playback picture needs approval to persist on the exact Songs row',
    () async {
      final r = await boot(_testPage('Songs', revision: 'before'));
      final row = await playingRow(r);
      b.calls.clear();
      final target = r.personalTarget(row)!;
      expect(target.playingImage, jpg);
      expect(r.personalTarget(r.libraryRows.first)?.playingImage, isNull);
      expect(target.coveredFolder, isFalse);
      expect(r.covers.personalCount, 0);
      final preview = (await preparePersonalCover(target.playingImage!))!;
      expect(await r.setPersonalCover(target, preview), isTrue);
      expect(r.covers.length, 0);
      expect(r.covers.personalCount, 1);
      r.accept(holding(changed: true));
      expect(r.thumbnail(row), preview);
      expect(await r.setPersonalCover(target, null), isFalse);
      expect(b.calls, isEmpty);
      final reopened = await boot(_testPage('Songs', revision: 'next'));
      expect(reopened.thumbnail(reopened.libraryRows[1]), preview);
      expect(reopened.thumbnail(reopened.libraryRows[2]), isNull);
      expect(reopened.artwork, isNull);
    },
  );
  test(
    'moved song, artwork or grant invalidates a playback picture review',
    () async {
      final preview = (await preparePersonalCover(jpg))!;
      for (final change in <void Function(Json)>[
        (s) => s['state']['lyricsKey'] = 'c' * 64,
        (s) => s['state']['album'] = 'Different',
        (s) => s['state']['duration'] = 170099,
        (s) => s['state']['artworkKey'] = 'a' * 64,
        (s) => s['connectionSetup']['coverScope'] = other,
        (s) => s['authorized'] = false,
        (s) => s['state']['capabilities']['canReadCovers'] = false,
      ]) {
        final r = await boot(_testPage('Songs', revision: 'before'));
        final row = await playingRow(r);
        final token = r.personalTarget(row)!;
        expect(token.playingImage, jpg);
        final next = holding();
        change(next);
        r.accept(next);
        expect(await r.setPersonalCover(token, preview), isFalse);
        expect(r.covers.personalCount, 0);
      }
    },
  );
  for (final isApple in [true, false]) {
    Json line({bool pictures = false, bool playing = true}) {
      final q = queue_data.page(
        isApple ? appleQueue() : markedQueue(active: 1),
        images: pictures,
      );
      if (playing) {
        q['artworkBase64'] = encoded;
        q['state']['artworkKey'] = hash;
      }
      return q;
    }

    Future<Remote> queuePhone(Json data) async {
      final r = Remote(b);
      addTearDown(() async {
        r.dispose();
        await r.covers.settled;
      });
      await r.covers.start();
      r.accept(data);
      await r.enterTab(2);
      r.accept(data);
      return r;
    }

    test(
      'queue Apple=$isApple is isolated from a personal Player picture even for the live row',
      () async {
        Json now({bool images = false}) {
          final q = line(playing: false, pictures: images);
          q['state'].addAll({
            'artist': 'Artist',
            'album': 'Release',
            'duration': 123456,
            'lyricsClockKey': 'c' * 64,
          });
          return q;
        }

        final r = await queuePhone(now());
        await r.enterTab(0);
        r.accept(now());
        final token = r.playerCover!;
        b.calls.clear();
        final preview = (await preparePersonalCover(jpg))!;
        expect(await r.setPersonalCover(token, preview), isTrue);
        expect(r.artwork, preview);
        expect(b.calls, isEmpty);
        await r.enterTab(2);
        r.accept(now());
        final first = r.queueArtwork(0, r.queue.first, editable: true);
        expect(first.image, isNull);
        expect(first.target!.playingImage, isNull);
        expect(first.target!.current, isNull);
        await r.enterTab(0);
        r.accept(now()..['queue'][0]['thumbKey'] = 'b' * 64);
        expect(r.playerCover, isNull);
        expect(r.artwork, isNull);
        r.accept(now(images: true));
        expect(r.playerCover, isNull);
        expect(r.artwork, jpg);
        expect(r.covers.personalCount, 1);
      },
    );

    test(
      'queue Apple=$isApple saves a personal cover only after the exact row is checked',
      () async {
        final r = await queuePhone(line());
        b.calls.clear();
        final token = r.queueArtwork(0, r.queue.first, editable: true).target!;
        expect(token.playingImage, jpg);
        expect(
          r.queueArtwork(2, r.queue[2], editable: true).target!.playingImage,
          isNull,
        );
        final preview = (await preparePersonalCover(jpg))!;
        expect(
          await r.setPersonalCover(token, preview, forSongs: true),
          isFalse,
        );
        expect(await r.setPersonalCover(token, preview), isTrue);
        expect(r.covers.personalCount, 1);
        expect(r.covers.length, 0);
        expect(b.calls, isEmpty);
        final again = await queuePhone(line(playing: false));
        Uint8List? picture(int i) =>
            again.queueArtwork(i, again.queue[i], editable: false).image;
        expect(picture(0), preview);
        expect(picture(2), isNull);
        expect(again.artwork, isNull);
        final token2 = again
            .queueArtwork(0, again.queue.first, editable: true)
            .target!;
        expect(token2.current, preview);
        again.accept(line(playing: false)..['queue'][0]['thumbKey'] = 'b' * 64);
        expect(picture(0), isNull);
        expect(await again.setPersonalCover(token2, null), isFalse);
        again.accept(line(playing: false, pictures: true));
        expect(picture(0), jpg);
        expect(
          again.queueArtwork(0, again.queue.first, editable: true).target,
          isNull,
        );
        expect(again.covers.personalCount, 1);
      },
    );
    test(
      'queue Apple=$isApple never saves from stale, altered or incomplete rows',
      () async {
        final png = (await preparePersonalCover(jpg))!;
        final r = await queuePhone(line());
        for (final change in <void Function(Json)>[
          (q) => q['queueRevision'] = '4' * 64,
          (q) => q['queue'][0]['title'] = 'Edited',
          (q) => q['queuePage']['total'] = 173,
          (q) => q['queueLoading'] = true,
          (q) => q['queue'][0]['thumbKey'] = 'broken',
          (q) => q['state']['capabilities']['canReadQueueCovers'] = false,
          (q) => q['state']['sourceEpoch'] = 'other-session',
          (q) => q['state']['artworkKey'] = 'b' * 64,
          (q) => q['connectionSetup']['coverScope'] = 'c' * 32,
          (q) => q['authorized'] = false,
        ]) {
          r.accept(line());
          final token = r
              .queueArtwork(0, r.queue.first, editable: true)
              .target!;
          final next = line();
          change(next);
          r.accept(next);
          expect(await r.setPersonalCover(token, png), isFalse);
          expect(r.covers.personalCount, 0);
        }
      },
    );
  }
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final isApple in [false, true]) {
      testWidgets(
        '$platform queue Apple=$isApple reviews current image without playing or opening Files',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(375, 730);
          addTearDown(t.view.reset);
          final r = Remote(b);
          await t.runAsync(r.covers.start);
          await t.pumpWidget(DX340App(remote: r));
          await t.pumpAndSettle();
          Json data({bool image = true}) {
            final q = queue_data.page(
              isApple ? appleQueue() : markedQueue(active: 1),
              images: false,
            );
            if (image) {
              q['state']['artworkKey'] = hash;
              q['artworkBase64'] = encoded;
            }
            return q;
          }

          r.accept(data());
          await t.pumpAndSettle();
          await t.tap(find.byKey(const ValueKey('tab-2')).hitTestable().last);
          await t.pumpAndSettle();
          r.accept(data());
          await t.pumpAndSettle();
          final label = find
              .text(r.queue.first['title'] as String)
              .hitTestable()
              .first;
          final initial = t.getCenter(label);
          b.calls.clear();
          Future<void> press(String text) async {
            final target = find.text(text).hitTestable();
            expect(target, findsOneWidget);
            await t.tap(target);
            await t.pumpAndSettle();
          }

          Future<void> settleImages(int n) async {
            for (var i = 0; i < 150 && r.covers.personalCount != n; i++) {
              await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 12)),
              );
              await t.pump(const Duration(milliseconds: 50));
            }
            await t.pumpAndSettle();
            expect(r.covers.personalCount, n);
            await t.pump(const Duration(seconds: 5));
          }

          await t.longPress(label);
          await t.pumpAndSettle();
          expect(find.text('Keep this cover?'), findsOneWidget);
          await press('Cancel');
          expect(r.covers.personalCount, 0);
          await t.longPress(label);
          await t.pumpAndSettle();
          await press('Keep cover');
          await settleImages(1);
          expect(r.covers.length, 0);
          r.accept(data(image: false));
          await t.pumpAndSettle();
          expect(t.getCenter(label), initial);
          expect(
            r.queueArtwork(0, r.queue.first, editable: true).image,
            isNotNull,
          );
          await t.longPress(label);
          await t.pumpAndSettle();
          await press('Remove cover');
          await settleImages(0);
          expect(t.getCenter(label), initial);
          expect(
            r.queueArtwork(0, r.queue.first, editable: true).image,
            isNull,
          );
          expect(b.calls, isEmpty);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }
    for (final section in ['Songs', 'Playlists', 'Music']) {
      testWidgets(
        '$platform hold an empty $section tile to choose, review and remove art without starting a song',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = const Size(375, 690);
          addTearDown(t.view.reset);
          final r = Remote(b);
          await t.runAsync(r.covers.start);
          await t.pumpWidget(DX340App(remote: r));
          await t.pumpAndSettle();
          r.accept(_testPage(section));
          await t.pumpAndSettle();
          await t.tap(find.byKey(const ValueKey('tab-1')).hitTestable().last);
          await t.pumpAndSettle();
          final row = r.libraryRows.first;
          final label = find.text(row['title'] as String).hitTestable().first;
          final before = t.getCenter(label);
          b.calls.clear();
          Future<void> press(String text) async {
            final button = find.text(text).hitTestable();
            expect(button, findsOneWidget);
            await t.tap(button);
            await t.pumpAndSettle();
          }

          Future<void> until(String message) async {
            for (
              var i = 0;
              i < 150 && find.text(message).evaluate().isEmpty;
              i++
            ) {
              await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 8)),
              );
              await t.pump(const Duration(milliseconds: 40));
            }
            await t.pumpAndSettle();
            expect(find.text(message), findsOneWidget);
          }

          await t.longPress(label);
          await t.pumpAndSettle();
          expect(find.text('Add a cover'), findsOneWidget);
          await press('Cancel');
          expect(b.calls, isEmpty);
          b.choice = jpg;
          await t.longPress(label);
          await t.pumpAndSettle();
          await press('Choose image');
          await until('Use this cover?');
          expect(r.covers.personalCount, 0);
          await press('Save cover');
          await until('Cover saved on this phone.');
          expect(r.covers.personalCount, 1);
          expect(r.thumbnail(row), isNotNull);
          expect(t.getCenter(label), before);
          await t.longPress(label);
          await t.pumpAndSettle();
          expect(find.text('Your cover'), findsOneWidget);
          await press('Remove cover');
          for (var i = 0; i < 100 && r.covers.personalCount > 0; i++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 8)),
            );
            await t.pump(const Duration(milliseconds: 50));
          }
          await t.pumpAndSettle();
          expect(r.covers.personalCount, 0);
          expect(r.thumbnail(row), isNull);
          expect(t.getCenter(label), before);
          expect(b.calls.map((e) => e.$1), ['pickCoverFile']);
          await t.pump(const Duration(seconds: 4));
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }
  }

  testWidgets('authorization changes during the picker discard the file', (
    t,
  ) async {
    final r = Remote(b);
    await t.pumpWidget(DX340App(remote: r));
    await t.pumpAndSettle();
    r.accept(_testPage('Music'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tab-1')).hitTestable().last);
    await t.pumpAndSettle();
    final pending = Completer<Uint8List>();
    b.choice = pending.future;
    b.calls.clear();
    await t.longPress(find.text('0.flac'));
    await t.pumpAndSettle();
    await t.tap(find.text('Choose image'));
    await t.pumpAndSettle();
    r.setForeground(false);
    pending.complete(jpg);
    await t.pumpAndSettle();
    r.accept(_testPage('Music', scope: other));
    r.accept(_testPage('Music'));
    r.setForeground(true);
    await t.pumpAndSettle();
    expect(find.text('Save cover'), findsNothing);
    expect(r.covers.personalCount, 0);
    expect(b.calls.map((e) => e.$1), ['pickCoverFile']);
    await t.pumpWidget(const SizedBox());
  });
}
