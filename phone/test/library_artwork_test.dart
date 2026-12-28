import 'dart:io';

import 'package:dx340_phone/apple_library.dart';
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apple_library_test.dart' show apple, frame;
import 'cover_store_test.dart' show encoded, hash, jpg, player, other;
import 'music_return_test.dart' show live;
import 'remote_test.dart' show FakeBridge;

class _Bridge extends FakeBridge {
  _Bridge({this.disk, this.initial});
  final Directory? disk;
  final Json? initial;

  @override
  Future<dynamic> call(String method, [Json args = const {}]) async {
    if (method == 'coverCacheDirectory') return disk?.path;
    if (method == 'snapshot' && initial != null) return initial;
    return super.call(method, args);
  }
}

Json _applePage(
  String section,
  String revision, {
  String? from,
  bool picture = false,
}) => frame(revision: revision, section: section, hasCover: picture)
  ..['collectionId'] = revision
  ..['scopeSource'] = Remote.appleMusic
  ..['scopeEpoch'] = 'live-${Remote.appleMusic}'
  ..['requestedParent'] = from;

Future<Remote> _collection(
  String section, {
  bool header = false,
  bool picture = false,
  String? from,
  bool wrongTitle = false,
  bool album = false,
  _Bridge? bridge,
}) async {
  final b = bridge ?? _Bridge();
  final r = Remote(b);
  if (b.disk != null) addTearDown(() => r.covers.settled);
  addTearDown(r.dispose);
  await r.covers.start();
  r.accept(apple(frame: _applePage(section, 'parent', picture: header)));
  await r.enterTab(1);
  await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
  expect(b.calls.single.$1, 'browse');
  final detail = _applePage(
    '',
    'detail',
    from: from ?? b.calls.single.$2['parent'],
    picture: picture,
  );
  if (wrongTitle) detail['title'] = 'Another list';
  if (album) {
    detail['albumTracks'] = true;
    for (var i = 0; i < 5; i++) {
      detail['items'][i]['trackNumber'] = i + 1;
    }
  }
  r.accept(apple(frame: detail));
  return r;
}

Json _mango(
  Json page, {
  String? owner,
  bool enabled = true,
  bool queue = true,
}) {
  final data = live(page, identity: owner ?? player);
  data['state']['capabilities'].addAll({
    'canReadMusicCovers': true,
    'canReadMangoCovers': enabled,
    'canBrowseMangoCategories': true,
    'canBrowseFolders': true,
    'canPlayMangoQueue': true,
    'canReadQueueCovers': queue,
    'canReadLibraryQueueCovers': queue,
    'canReadQueue': true,
    'continuousQueue': true,
  });
  return data;
}

Json _native({
  bool picture = true,
  String parent = 'albums',
  String title = 'First song',
}) => {
  'scopeSource': Remote.mango,
  'scopeEpoch': 'live-${Remote.mango}',
  'revision': 'live-${Remote.mango}',
  'continuous': true,
  'page': 0,
  'parent': parent,
  'requestedParent': parent,
  'items': [
    for (var i = 0; i < 3; i++)
      <String, dynamic>{
        'id': 'item-$i',
        'title': i == 0 ? title : 'Song $i',
        'subtitle': 'Artist',
        'playable': true,
        'browsable': false,
        if (picture && i < 2) 'thumbKey': hash,
        if (picture && i == 1) 'thumb': encoded,
      },
  ],
};

Json _mangoPlaylist(String revision, {String? from, bool picture = false}) {
  final detail = from != null;
  return {
    'scopeSource': Remote.mango,
    'scopeEpoch': 'live-${Remote.mango}',
    'continuous': true,
    'uiAssisted': true,
    'mangoPlaylist': true,
    'page': 0,
    'collectionId': revision,
    'revision': revision,
    'parent': 'mango-ui:playlists',
    'title': detail ? 'Evening' : 'Mango playlists',
    'requestedParent': from,
    if (detail) 'mangoPlaylistSize': 3,
    'items': [
      for (var i = 0; i < 3; i++)
        <String, dynamic>{
          'id': 'mango-ui:$revision:$i',
          'position': i + 1,
          'rowKey': i.toString() * 32,
          'title': detail
              ? 'Track $i'
              : i == 0
              ? 'Evening'
              : 'Other $i',
          'subtitle': detail ? 'Artist' : 'Existing playlist',
          'playable': detail,
          'browsable': !detail,
          if (picture && i == 0) 'queueThumbKey': hash,
          if (picture && i == 0) 'queueThumb': encoded,
        },
    ],
  };
}

Json _offline({bool saved = true, String? image = encoded, String? key}) {
  final data = live({}, phase: 'idle', saved: saved)
    ..['lastArtworkBase64'] = image;
  data['state'].addAll({
    'title': 'Remembered song',
    'artist': 'Example',
    'artworkKey': key ?? hash,
  });
  return data;
}

void main() {
  test(
    'Last track requires its own verified image and never becomes control or editable artwork',
    () {
      final b = _Bridge();
      final r = Remote(b)..accept(_offline());
      addTearDown(r.dispose);
      expect(r.lastTrackPicture, jpg);
      expect(r.artwork, isNull);
      expect(r.authorized, isFalse);
      for (final data in [
        _offline(saved: false),
        _offline(image: 'broken'),
        _offline(key: 'e' * 64),
        _offline(image: null)..['artworkBase64'] = encoded,
        _offline(image: 'a' * 65537),
        _mango({})..['lastArtworkBase64'] = encoded,
      ]) {
        r.accept(data);
        expect(r.lastTrackPicture, isNull);
      }
      expect(r.artwork, isNull);
      expect(b.calls, isEmpty);
    },
  );

  test(
    'only matching numbered album tracks can show the verified album image',
    () async {
      final album = await _collection('Albums', header: true, album: true);
      expect(album.albumTrackPicture(album.libraryRows.last), jpg);
      expect(album.albumTrackPicture(Json.of(album.libraryRows.last)), isNull);
      final row = album.libraryRows.first..['thumbKey'] = 'c' * 64;
      expect(album.albumTrackPicture(row), isNull);
      for (final r in [
        await _collection('Playlists', header: true),
        await _collection(
          'Albums',
          header: true,
          album: true,
          wrongTitle: true,
        ),
        await _collection('Albums', header: true, album: true, from: 'wrong'),
      ]) {
        expect(r.albumTrackPicture(r.libraryRows.first), isNull);
      }
    },
  );

  test(
    'an opened playlist can illustrate its own tile but never its other tracks',
    () async {
      final dir = await Directory.systemTemp.createTemp('dx340-tile-');
      addTearDown(() => dir.delete(recursive: true));
      final r = await _collection(
        'Playlists',
        picture: true,
        bridge: _Bridge(disk: dir),
      );
      expect(r.collectionCover, jpg);
      expect(r.thumbnail(r.libraryRows[1]), isNull);
      await r.covers.settled;
      final next = Remote(_Bridge(disk: dir));
      addTearDown(() => next.covers.settled);
      addTearDown(next.dispose);
      await next.covers.start();
      final parent = _applePage('Playlists', 'return');
      next.accept(apple(frame: parent));
      expect(next.playlistPicture(next.libraryRows.first), jpg);
      expect(next.thumbnail(next.libraryRows.first), isNull);
      expect(next.playlistPicture(next.libraryRows[1]), isNull);
      final duplicate = _applePage('Playlists', 'reordered');
      final first = duplicate['items'][0];
      duplicate['items'][1]['title'] = first['title'];
      duplicate['items'][1]['rowKey'] = first['rowKey'];
      next.accept(apple(frame: duplicate));
      expect(next.playlistPicture(next.libraryRows.first), isNull);
      next.accept(apple(frame: parent, scope: other));
      expect(next.playlistPicture(next.libraryRows.first), isNull);
      next.accept(apple(frame: parent, covers: false));
      expect(next.playlistPicture(next.libraryRows.first), isNull);
    },
  );

  test(
    'a changed parent cannot lend a song image to the previous playlist',
    () async {
      for (final r in [
        await _collection('Playlists', picture: true, from: 'wrong'),
        await _collection('Playlists', picture: true, wrongTitle: true),
      ]) {
        expect(r.collectionCover, isNull);
        r.accept(apple(frame: _applePage('Playlists', 'next')));
        expect(r.playlistPicture(r.libraryRows.first), isNull);
      }
    },
  );

  test(
    'Mango native references share one payload and stay scoped to the exact browser row',
    () async {
      final r = Remote(_Bridge());
      addTearDown(r.dispose);
      await r.covers.start();
      r.accept(_mango(_native()));
      expect(r.thumbnail(r.libraryRows.first), jpg);
      expect(r.thumbnail(r.libraryRows[1]), jpg);
      expect(r.thumbnail(r.libraryRows.last), isNull);
      expect(r.thumbnail(Json.of(r.libraryRows.first)), isNull);
      expect(r.libraryRows[1].containsKey('thumb'), isFalse);
      expect(r.covers.length, 1);
      for (final data in [
        _mango(_native(picture: false, parent: 'different')),
        _mango(_native(picture: false, title: 'Different')),
        _mango(_native(picture: false), owner: other),
        _mango(_native(), enabled: false),
        _mango(_native()..['scopeEpoch'] = 'stale'),
        _mango(_native()..['scopeSource'] = Remote.appleMusic),
        _mango(_native(picture: false)..['items'][0]['thumbKey'] = 'd' * 64),
        _mango(_native(picture: false)..['items'][0]['thumb'] = encoded),
      ]) {
        r.accept(_mango({}));
        r.accept(data);
        expect(r.thumbnail(r.libraryRows.first), isNull);
      }
      r.accept(_mango({}));
      r.accept(_mango(_native(picture: false)));
      expect(r.thumbnail(r.libraryRows.first), jpg);
    },
  );

  test(
    'late native bytes must agree with the accepted page and clearing cannot repopulate it',
    () async {
      final r = Remote(_Bridge());
      addTearDown(r.dispose);
      await r.covers.start();
      r.accept(_mango(_native()..['items'][1].remove('thumb')));
      expect(r.thumbnail(r.libraryRows.first), isNull);
      r.accept(_mango(_native()..['items'][0]['thumbKey'] = 'f' * 64));
      expect(r.covers.length, 0);
      r.accept(_mango(_native()));
      expect(r.thumbnail(r.libraryRows.first), jpg);
      await r.clearCovers();
      r.accept(_mango(_native()));
      expect(r.thumbnail(r.libraryRows.first), isNull);
    },
  );

  test(
    'Apple song queue hints are display only and never displace an explicit key',
    () {
      final page = _applePage('Songs', 'current');
      page['items'][0].addAll({'queueThumbKey': hash, 'queueThumb': encoded});
      page['items'][1].addAll({'queueThumbKey': hash, 'thumbKey': 'b' * 64});
      final data = apple(frame: page);
      data['state']['capabilities'].addAll({
        'canReadQueue': true,
        'canReadQueueCovers': true,
        'canReadLibraryQueueCovers': true,
        'continuousQueue': true,
      });
      final r = Remote(_Bridge())..accept(data);
      addTearDown(r.dispose);
      expect(r.queueIllustration(r.libraryRows.first), jpg);
      expect(r.thumbnail(r.libraryRows.first), isNull);
      expect(r.queueIllustration(r.libraryRows[1]), isNull);
      expect(r.libraryRows.first.containsKey('queueThumb'), isFalse);
      data['state']['capabilities']['canReadQueueCovers'] = false;
      r.accept(data);
      expect(r.queueIllustration(r.libraryRows.first), isNull);
    },
  );

  test(
    'Mango playlist uses a representative only after opening its exact detail',
    () async {
      final b = _Bridge();
      final r = Remote(b)..accept(_mango(_mangoPlaylist('list')));
      addTearDown(r.dispose);
      await r.enterTab(1);
      await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
      expect(b.calls.single.$2['knownCovers'], isA<List>());
      final parent = b.calls.single.$2['parent'];
      r.accept(_mango(_mangoPlaylist('detail', from: parent, picture: true)));
      expect(r.queueIllustration(r.libraryRows.first), jpg);
      expect(r.queueIllustration(r.libraryRows[1]), isNull);
      r.accept(_mango(_mangoPlaylist('return')));
      expect(r.thumbnail(r.libraryRows.first), jpg);
      expect(r.thumbnail(r.libraryRows[1]), isNull);
      expect(b.calls, hasLength(1));
    },
  );

  for (final mango in [true, false]) {
    testWidgets(
      'iPhone ${mango ? "Mango" : "Apple Music"} playlist tile uses its own first-page picture after returning',
      (t) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(375, 812);
        addTearDown(t.view.reset);
        final b = _Bridge();
        final r = Remote(b);
        await t.pumpWidget(DX340App(remote: r));
        await t.pumpAndSettle();
        Json list(String revision) => mango
            ? _mango(_mangoPlaylist(revision))
            : apple(frame: _applePage('Playlists', revision));
        r.accept(list('list'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('tab-1')).hitTestable().last);
        await t.pumpAndSettle();
        final tile = find.byWidgetPredicate(
          (widget) => widget is Cover && listEquals(widget.bytes, jpg),
        );
        expect(tile, findsNothing);
        final name = find.text(mango ? 'Evening' : 'Track 0');
        await t.tap(name);
        await t.pumpAndSettle();
        final parent = b.calls
            .lastWhere((call) => call.$1 == 'browse')
            .$2['parent'];
        expect(parent, isNotNull);
        r.accept(
          mango
              ? _mango(_mangoPlaylist('detail', from: parent, picture: true))
              : apple(
                  frame: _applePage('', 'detail', from: parent, picture: true),
                ),
        );
        await t.pumpAndSettle();
        expect(tile, findsWidgets);
        r.accept(list('back'));
        await t.pumpAndSettle();
        expect(tile, findsOneWidget);
        expect(t.getCenter(tile).dx, lessThan(t.getCenter(name).dx));
        expect(
          (t.getCenter(tile).dy - t.getCenter(name).dy).abs(),
          lessThan(20),
        );
        expect(b.calls.where((call) => call.$1 == 'send'), isEmpty);
        expect(t.takeException(), isNull);
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'iPhone shows ${mango ? "Mango" : "Apple Music"} pictures beside the right song',
      (t) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(375, 812);
        addTearDown(t.view.reset);
        final b = _Bridge();
        final r = Remote(b);
        await t.pumpWidget(DX340App(remote: r));
        await t.pumpAndSettle();
        if (mango) {
          r.accept(_mango(_native()));
        } else {
          final list = _applePage('Songs', 'list');
          list['items'][0].addAll({
            'queueThumbKey': hash,
            'queueThumb': encoded,
          });
          final data = apple(frame: list);
          data['state']['capabilities'].addAll({
            'canReadQueue': true,
            'canReadQueueCovers': true,
            'canReadLibraryQueueCovers': true,
            'continuousQueue': true,
          });
          r.accept(data);
        }
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('tab-1')).hitTestable().last);
        await t.pumpAndSettle();
        final images = find.byWidgetPredicate(
          (widget) => widget is Cover && listEquals(widget.bytes, jpg),
        );
        expect(images, findsNWidgets(mango ? 2 : 1));
        final name = find.text(mango ? 'First song' : 'Track 0');
        expect(t.getCenter(images.first).dx, lessThan(t.getCenter(name).dx));
        expect(
          (t.getCenter(images.first).dy - t.getCenter(name).dy).abs(),
          lessThan(20),
        );
        expect(b.calls.where((call) => call.$1 == 'send'), isEmpty);
        expect(t.takeException(), isNull);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  testWidgets('small iPhone offline track is illustrated but stays passive', (
    t,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await t.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final b = _Bridge(initial: _offline());
    final r = Remote(b);
    await t.pumpWidget(DX340App(remote: r));
    await t.pumpAndSettle();
    expect(find.text('Last track · offline'), findsOneWidget);
    expect(find.text('Remembered song'), findsOneWidget);
    expect(
      t
          .widgetList<Cover>(find.byType(Cover))
          .where((c) => listEquals(c.bytes, jpg)),
      hasLength(1),
    );
    expect(r.artwork, isNull);
    expect(b.calls.where((v) => v.$1 == 'browse' || v.$1 == 'send'), isEmpty);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'iPhone album retains the track number and art at large type',
    (t) async {
      final r = (await t.runAsync(
        () => _collection('Albums', header: true, album: true),
      ))!;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
              child: SizedBox(
                width: 305,
                child: AppleLibrary(
                  remote: r,
                  ios: true,
                  location: r.listLocation!,
                  onNext: (_) {},
                  footer: const [],
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(
        t
            .widgetList<Cover>(find.byType(Cover))
            .where((c) => listEquals(c.bytes, jpg))
            .length,
        greaterThan(1),
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
    timeout: const Timeout(Duration(seconds: 35)),
  );
}
