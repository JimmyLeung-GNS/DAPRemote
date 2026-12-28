import 'dart:convert';
import 'dart:io';

import 'package:dx340_phone/apple_library.dart' show Cover;
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'continuous_library_test.dart' show directory;
import 'cover_store_test.dart' show encoded, hash, jpg, digest, variant;
import 'music_return_test.dart' show live;
import 'remote_test.dart' show FakeBridge;

Json response({
  bool enabled = true,
  bool images = true,
  String? player,
  bool folders = false,
}) {
  final rows = directory(folders: folders);
  if (images) {
    rows['items'][0]['thumbKey'] = hash;
    rows['items'][1]['thumbKey'] = hash;
    rows['items'][1]['thumb'] = encoded;
    if (!folders) rows['items'][0]['musicLyricsFile'] = true;
  }
  final data = player == null ? live(rows) : live(rows, identity: player);
  if (enabled) data['state']['capabilities']['canReadMusicCovers'] = true;
  data['state']['capabilities']['canReadMusicLyrics'] = true;
  return data;
}

class _FolderDisk extends FakeBridge {
  _FolderDisk(this.directory);
  final Directory directory;

  @override
  Future<dynamic> call(String method, [Json args = const {}]) async =>
      method == 'coverCacheDirectory'
      ? directory.path
      : super.call(method, args);
}

Json _root({String revision = '1', String? player, String token = '0'}) {
  final page = response(images: false, folders: true, player: player);
  page['library']['collectionId'] = revision * 64;
  page['library']['items'][0]['id'] = 'music:folder:$token';
  return page;
}

Json _child({bool folders = true, bool images = true}) {
  final page = response(folders: folders, images: images);
  page['library'].addAll({
    'collectionId': '2' * 64,
    'title': 'Folder 0',
    'requestedParent': 'music:folder:0',
    'parent': 'music:folder:0',
  });
  return page;
}

void main() {
  for (final folders in [true, false]) {
    test(
      'a visited root folder reuses only its own first page after restart (albums $folders)',
      () async {
        final tmp = await Directory.systemTemp.createTemp('dx-folder-art-');
        addTearDown(() => tmp.delete(recursive: true));
        final disk = _FolderDisk(tmp);
        Future<Remote> boot() async {
          final r = Remote(disk);
          addTearDown(() async {
            r.dispose();
            await r.covers.settled;
          });
          await r.covers.start();
          return r;
        }

        final r = await boot();
        r.accept(_root());
        await r.enterTab(1);
        expect(r.thumbnail(r.libraryRows.first), isNull);
        await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
        r.accept(_root()..['library'] = {'loading': true});
        r.accept(_child(folders: folders));
        expect(r.thumbnail(r.libraryRows[2]), isNull);
        await r.back();
        r.accept(_root(token: 'fresh'));
        expect(r.thumbnail(r.libraryRows.first), jpg);
        expect(r.thumbnail(r.libraryRows[1]), isNull);
        expect(disk.calls.map((c) => c.$1), ['browse', 'browse']);
        await r.covers.settled;
        expect(r.covers.savedCount, 1);
        final next = await boot();
        for (final page in [
          _root(revision: '3'),
          _root(player: 'c' * 32),
          _root()..['library']['items'][0]['title'] = 'Moved',
          _root()..['library']['items'][0]['thumbKey'] = '8' * 64,
          _root()..['state']['capabilities']['canReadMusicCovers'] = false,
          _root()..['library']['invalidated'] = true,
          _child(folders: folders, images: false),
        ]) {
          next.accept(page);
          expect(next.thumbnail(next.libraryRows.first), isNull);
        }
        next.accept(_root(token: 'again'));
        expect(next.thumbnail(next.libraryRows.first), jpg);
        final update = _root(token: 'new');
        final bytes = variant(32);
        update['library']['items'][0].addAll({
          'thumbKey': digest(bytes),
          'thumb': base64Encode(bytes),
        });
        next.accept(update);
        expect(next.thumbnail(next.libraryRows.first), bytes);
        await next.clearCovers();
        next.accept(_root());
        expect(next.thumbnail(next.libraryRows.first), isNull);
        expect(disk.calls, hasLength(2));
      },
    );
  }
  test(
    'a rejected or unrelated directory can never seed a root picture',
    () async {
      for (final reason in [
        'title',
        'parent',
        'requested',
        'scope',
        'page',
        'expired',
        'raw',
        'unverified',
        'corrupt',
        'off',
      ]) {
        final r = Remote(FakeBridge());
        addTearDown(r.dispose);
        r.accept(_root());
        await r.enterTab(1);
        if (reason != 'raw') {
          await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
        }
        final child = _child();
        final frame = child['library'];
        switch (reason) {
          case 'title':
            frame['title'] = 'Another folder';
          case 'parent':
            frame['parent'] = 'music:folder:1';
          case 'requested':
            frame['requestedParent'] = 'music:folder:2';
          case 'scope':
            frame['scopeEpoch'] = 'old';
          case 'page':
            frame['page'] = 1;
          case 'expired':
            frame['invalidated'] = true;
          case 'unverified':
            frame.remove('collectionId');
          case 'corrupt':
            frame['items'][1]['thumb'] = 'broken';
          case 'off':
            child['state']['capabilities']['canReadMusicCovers'] = false;
        }
        r.accept(child);
        r.accept(_root(token: 'returned'));
        expect(r.thumbnail(r.libraryRows.first), isNull, reason: reason);
      }
    },
  );
  test(
    'nested folder previews need a confirmed parent and exact listings',
    () async {
      final r = Remote(FakeBridge());
      addTearDown(r.dispose);
      Future<void> enter({
        String revision = '1',
        String title = 'Folder 0',
      }) async {
        r.accept(
          _root(revision: revision)..['library']['items'][0]['title'] = title,
        );
        await r.enterTab(1);
        await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
        r.accept(_child(images: false)..['library']['title'] = title);
      }

      await enter();
      expect(r.thumbnail(r.libraryRows[1]), isNull);
      await r.activateRow(r.listIdentity!, 1, r.libraryRows[1]);
      final album = _child(folders: false);
      album['library'].addAll({
        'title': 'Folder 1',
        'parent': 'music:folder:1',
        'requestedParent': 'music:folder:1',
        'collectionId': '3' * 64,
      });
      r.accept(album);
      await r.back();
      r.accept(_child(images: false));
      expect(r.thumbnail(r.libraryRows[1]), jpg);
      expect(r.thumbnail(r.libraryRows[2]), isNull);

      await r.back();
      await enter(title: 'Other artist');
      expect(r.thumbnail(r.libraryRows[1]), isNull);
      await r.back();
      await enter(revision: '4');
      expect(r.thumbnail(r.libraryRows[1]), isNull);
      await r.back();
      await enter();
      expect(r.thumbnail(r.libraryRows[1]), jpg);
      r.accept(_child(images: false)..['library']['collectionId'] = '5' * 64);
      expect(r.thumbnail(r.libraryRows[1]), isNull);
      r.accept(_child(images: false));
      expect(r.thumbnail(r.libraryRows[1]), isNull);
      await r.back();
      await enter();
      expect(r.thumbnail(r.libraryRows[1]), jpg);
      await r.clearCovers();
      expect(r.thumbnail(r.libraryRows[1]), isNull);
    },
  );

  test('a late first-page payload finishes only a live folder visit', () async {
    for (final cleared in [false, true]) {
      final r = Remote(FakeBridge());
      addTearDown(r.dispose);
      r.accept(_root());
      await r.enterTab(1);
      await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
      final partial = _child();
      partial['library']['items'][1].remove('thumb');
      r.accept(partial);
      expect(r.thumbnail(r.libraryRows.first), isNull);
      if (cleared) await r.clearCovers();
      r.accept(_child());
      await r.back();
      r.accept(_root(token: 'returned'));
      expect(r.thumbnail(r.libraryRows.first), cleared ? isNull : jpg);
    }
  });

  test(
    'the same Music file recovers missing covers after restart without sharing names or duplicating images',
    () async {
      final tmp = await Directory.systemTemp.createTemp('dx-file-art-');
      addTearDown(() => tmp.delete(recursive: true));
      final disk = _FolderDisk(tmp);
      Future<Remote> boot() async {
        final r = Remote(disk);
        addTearDown(() async {
          r.dispose();
          await r.covers.settled;
        });
        await r.covers.start();
        return r;
      }

      Json files({bool art = false, String visit = 'new', String? player}) {
        final data = response(images: art, player: player);
        data['library']['collectionId'] = '2' * 64;
        for (final (i, row) in (data['library']['items'] as List).indexed) {
          row['id'] = 'mango-ui:music:$visit-$i';
        }
        return data;
      }

      final r = await boot();
      r.accept(files(art: true, visit: 'old'));
      await r.covers.settled;
      expect(r.covers.length, 1);
      expect(
        tmp.listSync().where((f) => f.path.endsWith('.jpg')),
        hasLength(1),
      );
      final next = await boot();
      next.accept(files());
      expect(next.thumbnail(next.libraryRows[0]), jpg);
      expect(next.thumbnail(next.libraryRows[1]), jpg);
      expect(next.thumbnail(next.libraryRows[2]), isNull);
      expect(next.libraryRows[1]['id'], 'mango-ui:music:new-1');
      expect(next.libraryRows[0]['thumbKey'], isNull);
      final unrelated = {
        ...next.libraryRows.first,
        'id': 'mango-ui:music:former',
      };
      expect(next.thumbnail(unrelated), isNull);
      expect(disk.calls, isEmpty);
      for (final item in [
        files(player: 'a' * 32),
        files()..['library']['collectionId'] = '4' * 64,
        files()..['library']['items'][0]['title'] = 'Different.flac',
        files()..['library']['items'][0]['thumbKey'] = 'f' * 64,
        files()..['library']['items'][0]['thumbKey'] = '',
        files()..['library']['items'][0]['thumb'] = encoded,
        files()..['state']['capabilities']['canReadMusicCovers'] = false,
      ]) {
        final device = await boot();
        device.accept(item);
        expect(device.thumbnail(device.libraryRows.first), isNull);
      }
      await next.clearCovers();
      next.accept(files());
      expect(next.thumbnail(next.libraryRows.first), isNull);
      expect(tmp.listSync(), isEmpty);
    },
  );

  test(
    'restores songs in a visited Music folder only under the same parent',
    () async {
      final tmp = await Directory.systemTemp.createTemp('dx-child-art-');
      addTearDown(() => tmp.delete(recursive: true));
      final disk = _FolderDisk(tmp);
      Future<Remote> child({
        String revision = '1',
        String label = 'Folder 0',
        bool art = false,
        bool tapped = true,
      }) async {
        final r = Remote(disk);
        addTearDown(() async {
          r.dispose();
          await r.covers.settled;
        });
        await r.covers.start();
        if (tapped) {
          r.accept(
            _root(revision: revision)..['library']['items'][0]['title'] = label,
          );
          await r.enterTab(1);
          await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
        }
        r.accept(
          _child(folders: false, images: art)..['library']['title'] = label,
        );
        await r.covers.settled;
        return r;
      }

      await child(art: true);
      for (final r in [
        await child(revision: '3'),
        await child(label: 'Other'),
        await child(tapped: false),
      ]) {
        expect(r.thumbnail(r.libraryRows.first), isNull);
      }
      final same = await child();
      expect(same.thumbnail(same.libraryRows.first), jpg);
      expect(same.thumbnail(same.libraryRows[1]), jpg);
      expect(same.thumbnail(same.libraryRows[2]), isNull);
    },
  );

  test('A Music page requests previews only from a capable player', () async {
    for (final enabled in [false, true]) {
      final bridge = FakeBridge();
      final r = Remote(bridge)
        ..accept(response(enabled: enabled, folders: true));
      addTearDown(r.dispose);
      await r.enterTab(1);
      await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
      final request = bridge.calls.lastWhere((c) => c.$1 == 'browse').$2;
      expect(request['knownCovers'], enabled ? [hash.substring(0, 16)] : null);
      expect(r.covers.length, enabled ? 1 : 0);
    }
  });

  test(
    'a late Music picture fills the existing rows without changing their actions',
    () async {
      final b = FakeBridge();
      final first = response();
      first['library']['items'][1].remove('thumb');
      final r = Remote(b)..accept(first);
      addTearDown(r.dispose);
      final before = r.libraryRows;
      final action = r.listIdentity;
      expect(r.thumbnail(before.first), isNull);
      r.accept(response());
      expect(r.thumbnail(before.first), jpg);
      expect(r.thumbnail(before[1]), jpg);
      expect(r.listIdentity, same(action));
      expect(r.libraryRows.first, same(before.first));
      expect(r.libraryRows.first['musicLyricsFile'], isTrue);
      expect(b.calls.where((c) => c.$1 == 'browse'), isEmpty);
    },
  );

  test(
    'an incomplete Music page cannot refill the cache after a clear',
    () async {
      final r = Remote(FakeBridge());
      addTearDown(r.dispose);
      Json partial() {
        final data = response();
        data['library']['items'][2]['thumbKey'] = '7' * 64;
        return data;
      }

      r.accept(partial());
      expect(r.covers.length, 1);
      await r.clearCovers();
      r.accept(partial());
      expect(r.covers.length, 0);
      expect(r.thumbnail(r.libraryRows.first), isNull);
    },
  );

  test(
    'Music references survive deduplication without persisting commands or matching by title',
    () async {
      final r = Remote(FakeBridge())..accept(response());
      addTearDown(r.dispose);
      final rows = r.libraryRows;
      expect(rows, hasLength(3));
      expect(r.thumbnail(rows[0]), jpg);
      expect(r.thumbnail(rows[1]), jpg);
      expect(rows[1].containsKey('thumb'), isFalse);
      expect(r.thumbnail(rows[2]), isNull);
      expect(r.covers.length, 1);
      await r.clearCovers();
      r.accept(response());
      expect(
        r.covers.length,
        0,
        reason: 'stale snapshots must not repopulate a cleared cache',
      );
      final refresh = response();
      refresh['library']['items'][0]['id'] = 'mango-ui:music:refreshed';
      r.accept(refresh);
      expect(r.covers.length, 1);
      final other = response(player: 'b' * 32);
      other['library']['items'][1].remove('thumb');
      r.accept(other);
      expect(r.thumbnail(r.libraryRows.first), isNull);
    },
  );

  test('Expired and unsupported Music pages cannot supply saved previews', () {
    for (final mutate in <void Function(Json)>[
      (d) => d['library']['scopeEpoch'] = 'previous',
      (d) => d['library']['revision'] = 'previous',
      (d) => d['library']['scopeSource'] = Remote.appleMusic,
      (d) => d['library']['uiAssisted'] = true,
      (d) => d['library']['invalidated'] = true,
      (d) => d['library']['items'][1]['thumbKey'] = 'f' * 64,
      (d) => d['library']['items'][1]['thumb'] = 'not a valid JPEG',
      (d) => d['authorized'] = false,
    ]) {
      final d = response();
      mutate(d);
      final r = Remote(FakeBridge())..accept(d);
      addTearDown(r.dispose);
      expect(r.covers.length, 0);
    }
  });

  test('M4A artwork is display-only on an unavailable Music row', () async {
    for (final kind in ['m4a', 'M4A', 'txt', 'm4p', 'flac']) {
      final data = response(images: false);
      data['library']['items'][0].addAll({
        'title': '01. First.$kind',
        'playable': false,
        'browsable': false,
        'id': 'music:unavailable:id',
        'thumbKey': hash,
        'thumb': encoded,
      });
      final b = FakeBridge();
      final remote = Remote(b)..accept(data);
      addTearDown(remote.dispose);
      await remote.enterTab(1);
      final item = remote.libraryRows.first;
      expect(remote.thumbnail(item), kind.toLowerCase() == 'm4a' ? jpg : null);
      b.calls.clear();
      await remote.activateRow(remote.listIdentity!, 0, item);
      expect(b.calls, isEmpty);
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform keeps song positions and the lyric hint while adding artwork',
      (t) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(375, 812);
        addTearDown(t.view.reset);
        final r = Remote(FakeBridge());
        await t.pumpWidget(DX340App(remote: r));
        await t.pumpAndSettle();
        r.accept(response());
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('tab-1')).hitTestable().last);
        await t.pumpAndSettle();
        final images = find.byWidgetPredicate(
          (widget) =>
              widget is Cover && widget.bytes != null && widget.size == 36,
        );
        expect(images, findsNWidgets(2));
        expect(find.byIcon(Icons.lyrics_outlined), findsOneWidget);
        final before = t.getCenter(find.text('0.flac'));
        await r.clearCovers();
        await t.pumpAndSettle();
        expect(images, findsNothing);
        expect(t.getCenter(find.text('0.flac')), before);
        expect(t.takeException(), isNull);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}
