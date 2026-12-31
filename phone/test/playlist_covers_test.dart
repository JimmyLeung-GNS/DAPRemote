import 'package:dx340_phone/cover_store.dart';
import 'package:dx340_phone/main.dart' show DX340App;
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'apple_library_test.dart' show apple, frame;
import 'cover_store_test.dart' show jpg, other, player, hash, encoded;
import 'remote_test.dart' show FakeBridge;

class _Bridge extends FakeBridge {
  @override
  Future<dynamic> call(String method, [Json args = const {}]) {
    if (method == 'coverCacheDirectory') return Future.value(null);
    return super.call(method, args);
  }
}

Json _page(
  String revision, {
  String section = 'Playlists',
  String? parent,
  int count = 1,
  String? search,
  bool end = true,
}) {
  final page =
      frame(
          revision: revision,
          section: section,
          count: count,
          hasCover: search != null,
          end: end,
        )
        ..['scopeSource'] = Remote.appleMusic
        ..['scopeEpoch'] = 'live-${Remote.appleMusic}'
        ..['collectionId'] = revision
        ..['requestedParent'] = parent;
  if (section == 'Songs') page['appleSongSearch'] = true;
  if (search != null) {
    page['appleSongQuery'] = search;
    page['requestedParent'] = 'ui:search-songs';
    page['items'][0]['title'] = search;
  }
  return page;
}

Future<(Remote, FakeBridge)> _start({
  int count = 1,
  void Function(Json)? change,
}) async {
  final bridge = _Bridge();
  final r = Remote(bridge)..accept(apple(frame: _page('list')));
  addTearDown(r.dispose);
  await r.enterTab(1);
  await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
  final detail = _page(
    'detail',
    section: '',
    parent: bridge.calls.single.$2['parent'],
    count: count,
  );
  change?.call(detail);
  r.accept(apple(frame: detail));
  bridge.calls.clear();
  return (r, bridge);
}

Future<void> _tick() => Future<void>.delayed(Duration.zero);

Future<void> _return(Remote r, FakeBridge b, {int count = 1}) async {
  expect(b.calls.last.$2['section'], 'Playlists');
  r.accept(apple(frame: _page('fresh')));
  await _tick();
  expect(b.calls.last.$2['parent'], 'ui:fresh:0');
  r.accept(
    apple(
      frame: _page(
        'fresh-detail',
        section: '',
        parent: 'ui:fresh:0',
        count: count,
      ),
    ),
  );
  await _tick();
}

Json _scrolled(
  String revision,
  int number,
  String previous,
  List<int> indices, {
  String collection = 'detail',
}) {
  final page = _page(revision, section: '', end: false)
    ..['collectionId'] = collection
    ..['page'] = number
    ..['previousId'] = 'ui:$revision:previous'
    ..['requestedParent'] = 'ui:$previous:scroll'
    ..['nextPage'] = number + 1;
  page['items'] = [
    for (final (i, index) in indices.indexed)
      {
        ...page['items'][0] as Json,
        'id': 'ui:$revision:$i',
        'title': 'Track $index',
        'rowKey': index.toRadixString(16).padLeft(32, '0'),
      }..remove('position'),
  ];
  return page;
}

Future<void> _append(Remote r, Json page) async {
  r.userScrolled(1);
  final more = r.extendLibrary();
  await _tick();
  r.accept(apple(frame: page));
  await more;
}

void _image(Json row) {
  row['thumbKey'] = hash;
  row['thumb'] = encoded;
}

void _seed(Json page) {
  page['nextPage'] = 1;
  page['parent'] = 'ui:${page['revision']}:scroll';
  for (final row in page['items']) {
    _image(row);
  }
}

Json _window(
  String name,
  int number,
  String previous, {
  String collection = 'detail',
}) {
  final first = 4 + (number - 1) * 4;
  final page = _scrolled(name, number, previous, [
    for (var j = 0; j < 5; j++) first + j,
  ], collection: collection);
  for (final row in page['items']) {
    if (!['Track 5', 'Track 9'].contains(row['title'])) _image(row);
  }
  return page;
}

void main() {
  for (final mode in [
    'fresh',
    'during read',
    'old row handle',
    'old scroll handle',
    'wrong list',
    'wrong epoch',
    'moved',
    'previous',
    'different label',
    'wrong request',
    'old revision',
  ]) {
    test(
      'One song after a header scroll requires a fresh read, $mode',
      () async {
        void seed(Json page) {
          page['items'][0]['position'] = 1;
          page['parent'] = 'ui:detail:scroll';
          page['nextPage'] = 1;
        }

        final (r, b) = await _start(change: seed);
        final before = r.listIdentity!;
        final song = r.libraryRows.single;
        final last = _scrolled('last', 1, 'detail', [0])
          ..['parent'] = 'ui:current'
          ..['nextPage'] = null;
        last['items'][0]['position'] = 1;
        _image(last['items'][0]);
        r.userScrolled(1);
        final loading = r.extendLibrary();
        await _tick();
        final tap = mode == 'during read'
            ? r.activateRow(before, 0, song)
            : null;
        r.accept(apple(frame: last));
        await loading;
        await tap;
        expect(r.libraryInvalidated, isFalse);
        expect(r.listHasMore, isFalse);
        expect(r.listIdentity, isNot(same(before)));
        expect(r.libraryRows.single, same(song));
        expect(r.thumbnail(song), jpg);
        await r.activateRow(before, 0, song);
        await r.playItem(
          last['items'][0],
          revision: 'last',
          sourceScope: r.scope,
        );
        expect(b.calls.map((e) => e.$1), ['browse']);
        if (mode == 'during read') return;
        final activation = r.activateRow(r.listIdentity!, 0, song);
        await _tick();
        expect(b.calls.last.$2, {'parent': 'ui:last:previous', 'page': 0});
        final fresh = _page(
          'fresh',
          section: '',
          count: 1,
          end: false,
          parent: 'ui:last:previous',
        )..['collectionId'] = 'detail';
        final row = fresh['items'][0] as Json;
        row['position'] = 1;
        switch (mode) {
          case 'old row handle':
            row['id'] = 'ui:detail:0';
          case 'old scroll handle':
            fresh['parent'] = 'ui:detail:scroll';
          case 'wrong list':
            fresh['collectionId'] = 'other';
          case 'wrong epoch':
            fresh['scopeEpoch'] = 'changed';
          case 'moved':
            row['position'] = 2;
          case 'previous':
            fresh['previousId'] = 'ui:fresh:previous';
          case 'different label':
            row['title'] = 'Changed';
          case 'wrong request':
            fresh['requestedParent'] = 'ui:old:previous';
          case 'old revision':
            fresh['revision'] = 'detail';
        }
        r.accept(apple(frame: fresh));
        await activation;
        final commands = b.calls.where((e) => e.$1 == 'send');
        if (mode == 'fresh') {
          expect(commands.single.$2['args'], {
            'item': 'ui:fresh:0',
            'revision': 'fresh',
          });
        } else {
          expect(commands, isEmpty);
          expect(r.libraryInvalidated, isTrue);
        }
      },
    );
  }

  test(
    'A confirmed playlist open uses only the native image reply budget',
    () async {
      final b = _Bridge();
      final r = Remote(b)..accept(apple(frame: _page('list')));
      addTearDown(r.dispose);
      await r.enterTab(1);
      await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
      expect(b.calls.single.$1, 'browse');
      expect(b.calls.single.$2, {
        'parent': 'ui:list:0',
        'knownCovers': [],
        'artworkSync': true,
      });
      expect(r.syncingArtwork, isFalse);
      expect(r.artworkProgress, isNull);
      expect(r.artworkBookmark, isNull);
    },
  );

  for (final silence in [false, true]) {
    testWidgets(
      'Slow user scroll keeps its playlist covers without replay ($silence)',
      (tester) async {
        final (r, b) =
            await tester.runAsync(() => _start(count: 5, change: _seed)) ??
            (throw StateError('start'));
        r.userScrolled(1);
        final extend = r.extendLibrary();
        await tester.pump();
        expect(b.calls.single.$1, 'browse');
        expect(b.calls.single.$2['artworkSync'], isTrue);
        expect(r.syncingArtwork, isFalse);
        await tester.pump(const Duration(seconds: 14));
        expect(r.appending, isTrue);
        if (silence) {
          await tester.pump(const Duration(seconds: 8));
        } else {
          final middle = _scrolled('middle', 1, 'detail', [4, 5, 6]);
          _image(middle['items'].last);
          r.accept(apple(frame: middle));
        }
        await tester.pump();
        await extend;
        expect(r.libraryInvalidated, silence);
        expect(r.appending, isFalse);
        expect(b.calls, hasLength(1));
        expect(r.artworkBookmark, isNull);
      },
    );
  }

  for (final change in [
    'same',
    'changed key',
    'changed epoch',
    'reused row',
    'stale control',
    'reordered',
    'repeated',
    'different parent',
    'tap in flight',
    'tap after display',
    'filtered',
  ]) {
    test(
      'Scrolled playlist retains the pictured tail only with proof: $change',
      () async {
        final (r, b) = await _start(count: 5, change: _seed);
        final middle = _scrolled('middle', 1, 'detail', [
          for (int i = 4; i <= 18; i++) i,
        ]);
        if (change == 'repeated') {
          final copy = middle['items'][0];
          copy['rowKey'] = middle['items'][12]['rowKey'];
          copy['title'] = middle['items'][12]['title'];
        }
        await _append(r, middle);
        final location = r.listLocation;
        final gesture = r.listIdentity!;
        final last = r.libraryRows.last;
        final size = r.libraryRows.length;
        expect(r.thumbnail(last), isNull);
        final tail =
            _scrolled('tail', 2, 'middle', [for (int i = 10; i <= 18; i++) i])
              ..['parent'] = 'ui:current'
              ..['nextPage'] = null;
        _image(tail['items'].last);
        switch (change) {
          case 'changed key':
            tail['items'][2]['rowKey'] = 'f' * 32;
          case 'changed epoch':
            tail['scopeEpoch'] = 'old';
          case 'reused row':
            tail['items'][0]['id'] = middle['items'][9]['id'];
          case 'stale control':
            tail['previousId'] = middle['previousId'];
          case 'reordered':
            final rows = tail['items'] as List;
            rows.insert(2, rows.removeAt(3));
          case 'different parent':
            tail['requestedParent'] = 'ui:other:scroll';
          case 'filtered':
            tail['appleSongQuery'] = 'album';
        }
        r.userScrolled(1);
        final more = r.extendLibrary();
        await _tick();
        final pending = change == 'tap in flight'
            ? r.activateRow(gesture, size - 1, last)
            : null;
        r.accept(apple(frame: tail));
        await more;
        await pending;
        expect(b.calls.every((entry) => entry.$1 == 'browse'), isTrue);
        expect(b.calls, hasLength(2));
        expect(r.libraryRows, hasLength(size));
        expect(r.libraryRows.last, same(last));
        final valid = const {
          'same',
          'tap in flight',
          'tap after display',
        }.contains(change);
        expect(r.libraryInvalidated, !valid);
        if (!valid) {
          expect(r.thumbnail(last), isNull);
          return;
        }
        expect(r.listLocation, same(location));
        expect(r.listHasMore, isFalse);
        expect(r.listIdentity, isNot(same(gesture)));
        expect(r.thumbnail(last), jpg);
        await r.activateRow(gesture, size - 1, last);
        await r.playItem(
          r.library['items'].last,
          revision: 'tail',
          sourceScope: r.scope,
        );
        expect(b.calls, hasLength(2));
        if (change == 'tap after display') {
          final activation = r.activateRow(r.listIdentity!, size - 1, last);
          await _tick();
          expect(b.calls.last.$1, 'browse');
          expect(b.calls.last.$2, {'parent': 'ui:tail:previous', 'page': 1});
          final earlier = _scrolled('earlier', 1, 'detail', [
            for (int i = 4; i <= 18; i++) i,
          ])..['requestedParent'] = 'ui:tail:previous';
          r.accept(apple(frame: earlier));
          await activation;
          expect(b.calls.where((call) => call.$1 == 'send').single.$2['args'], {
            'item': 'ui:earlier:14',
            'revision': 'earlier',
          });
        }
      },
    );
  }
  for (final variant in [
    'built-in',
    'other position',
    'space',
    'other playlist',
    'album',
  ]) {
    test(
      'Treats Favourite Songs as a special display name only for $variant',
      () async {
        final b = _Bridge();
        final title = variant == 'other playlist'
            ? 'Summer'
            : 'Favourite Songs';
        final parent = _page('overview');
        parent['items'][0]['title'] = title;
        if (variant == 'other position') parent['items'][0]['position'] = 4;
        final r = Remote(b)..accept(apple(frame: parent));
        addTearDown(r.dispose);
        await r.enterTab(1);
        await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
        final id = b.calls.single.$2['parent'];
        final detail = _page('detail', section: '', parent: id)
          ..['title'] = title + (variant == 'space' ? ' ' : '\u00a0\u00a0')
          ..addAll({'thumbKey': hash, 'thumb': encoded});
        if (variant == 'album') detail['albumTracks'] = true;
        r.accept(apple(frame: detail));
        expect(r.missingLibraryCovers, variant == 'built-in' ? 1 : 0);
        await r.openSection('Playlists');
        final again = _page('again')..['items'] = parent['items'];
        r.accept(apple(frame: again));
        expect(
          r.thumbnail(r.libraryRows.first),
          variant == 'built-in' ? jpg : null,
        );
        expect(b.calls.every((call) => call.$1 == 'browse'), isTrue);
      },
    );
  }

  Json grid(String label, int page, int last) {
    final name = '$label$page';
    final result = _page(name, count: 7, end: page == last)
      ..['collectionId'] = label
      ..['page'] = page
      ..['nextPage'] = page < last ? page + 1 : null;
    if (page > 0) {
      result['previousId'] = 'ui:$name:previous';
      result['requestedParent'] = 'ui:$label${page - 1}:scroll';
    }
    for (var i = 0; i < 7; i++) {
      final index = page * 7 + i;
      result['items'][i]['title'] = 'Playlist $index';
      result['items'][i]['position'] = index;
      result['items'][i]['rowKey'] = index.toRadixString(16).padLeft(32, '0');
    }
    return result;
  }

  for (final problem in ['none', 'replacement', 'stop']) {
    test('Repair a visible playlist after 98 folders ($problem)', () async {
      final b = _Bridge();
      final r = Remote(b)..accept(apple(frame: grid('a', 0, 14)));
      addTearDown(r.dispose);
      await r.enterTab(1);
      for (var page = 1; page <= 14; page++) {
        await _append(r, grid('a', page, 14));
        expect(
          r.missingLibraryCovers,
          page < 4
              ? 4
              : page < 8
              ? 2
              : 1,
        );
      }
      expect(r.libraryRows.length, 105);
      b.calls.clear();
      final done = r.findLibraryCovers(r.listLocation!, visible: [102, 103]);
      await _tick();
      expect(b.calls.single.$2['section'], 'Playlists');
      for (var page = 0; page <= 14; page++) {
        if (page > 0) {
          expect(b.calls.last.$2['parent'], 'ui:b${page - 1}:scroll');
        }
        final fresh = grid('b', page, 14);
        if (page == 14 && problem == 'replacement') {
          fresh['items'][4]['rowKey'] = 'a' * 32;
        }
        if (problem == 'stop' && page == 5) {
          r.stopFindingCovers();
          r.accept(apple(frame: fresh));
          expect(await done, isNull);
          expect(b.calls, hasLength(6));
          return;
        }
        r.accept(apple(frame: fresh));
        await _tick();
      }
      if (problem == 'replacement') {
        expect(await done, isNull);
        expect(b.calls, hasLength(15));
      } else {
        expect(b.calls.last.$2['parent'], 'ui:b14:4');
        final detail = _page('new', section: '', parent: 'ui:b14:4')
          ..['title'] = 'Playlist 102'
          ..addAll({'thumbKey': hash, 'thumb': encoded});
        r.accept(apple(frame: detail));
        await _tick();
        expect(b.calls.last.$2['section'], 'Playlists');
        r.accept(apple(frame: grid('c', 0, 14)));
        expect(await done, 1);
        for (var page = 1; page <= 14; page++) {
          await _append(r, grid('c', page, 14));
        }
        expect(r.thumbnail(r.libraryRows[102]), jpg);
        expect(r.thumbnail(r.libraryRows[103]), isNull);
      }
      expect(b.calls.every((call) => call.$1 == 'browse'), isTrue);
    });
  }

  for (final issue in [
    'none',
    'no anchor',
    'repeat',
    'gap',
    'duplicate anchor',
    'no previous',
    'unverified first',
  ]) {
    test(
      'unnumbered playlist covers require a continuous, unique overlap ($issue)',
      () async {
        final (r, b) = await _start(
          count: 5,
          change: (q) {
            _seed(q);
            if (issue == 'unverified first') q['items'][3].remove('position');
            if (issue == 'gap') q['items'][4]['position'] = 7;
            if (issue == 'duplicate anchor') {
              q['items'][0]['title'] = 'Track 4';
              q['items'][0]['rowKey'] = q['items'][4]['rowKey'];
            }
          },
        );
        final page = _scrolled('second', 1, 'detail', [
          if (issue != 'no anchor') 4,
          5,
          6,
          7,
          if (issue == 'repeat') 5,
        ]);
        if (issue == 'no previous') page['previousId'] = null;
        for (final row in page['items']) {
          if (row['title'] != 'Track 5') _image(row);
        }
        await _append(r, page);
        expect(r.libraryInvalidated, isFalse);
        expect(r.libraryRows[5]['position'], isNull);
        expect(r.missingLibraryCovers, issue == 'none' ? 1 : 0);
        expect(b.calls, hasLength(1));
      },
    );
  }

  for (final issue in [
    'none',
    'reordered',
    'stopped',
    'changed prefix',
    'different collection',
    'moved playlist',
  ]) {
    test(
      'revalidates long playlist before assigning covers or scroll offset ($issue)',
      () async {
        final (r, b) = await _start(count: 5, change: _seed);
        await _append(r, _window('two', 1, 'detail'));
        await _append(r, _window('three', 2, 'two'));
        await _append(r, _window('four', 3, 'three'));
        expect(r.libraryRows, hasLength(17));
        expect(r.missingLibraryCovers, 2);
        expect(
          r.libraryRows.skip(5).every((row) => row['position'] == null),
          isTrue,
        );
        final offset = r.listScrollLocation;
        final old = r.listIdentity;
        final done = r.findLibraryCovers(r.listLocation!, visible: [9, 10]);
        await _tick();
        expect(b.calls.last.$2['section'], 'Songs');
        r.accept(apple(frame: _page('songs', section: 'Songs')));
        await _tick();
        for (final i in [9, 5]) {
          expect(b.calls.last.$2['songQuery'], 'Track $i');
          r.accept(
            apple(
              frame: _page('hit$i', section: 'Songs', search: 'Track $i'),
            ),
          );
          await _tick();
        }
        expect(b.calls.last.$2['section'], 'Playlists');
        final list = _page('new');
        if (issue == 'moved playlist') list['items'][0]['position'] = 10;
        r.accept(apple(frame: list));
        await _tick();
        if (issue != 'moved playlist') {
          expect(b.calls.last.$2['parent'], 'ui:new:0');
          final head = _page('back', section: '', parent: 'ui:new:0', count: 5);
          _seed(head);
          if (issue == 'changed prefix') head['items'][0]['rowKey'] = 'a' * 32;
          r.accept(apple(frame: head));
          await _tick();
          if (issue != 'changed prefix') {
            expect(b.calls.last.$2['parent'], 'ui:back:scroll');
            final second = _window(
              'back-two',
              1,
              'back',
              collection: issue == 'different collection' ? 'foreign' : 'back',
            );
            if (issue == 'reordered') second['items'][1]['title'] = 'Changed';
            if (issue == 'stopped') r.stopFindingCovers();
            r.accept(apple(frame: second));
            await _tick();
            if (issue == 'none') {
              expect(b.calls.last.$2['parent'], 'ui:back-two:scroll');
              r.accept(
                apple(
                  frame: _window(
                    'back-three',
                    2,
                    'back-two',
                    collection: 'back',
                  ),
                ),
              );
              await _tick();
              expect(b.calls.last.$2['parent'], 'ui:back-three:scroll');
              r.accept(
                apple(
                  frame: _window(
                    'back-four',
                    3,
                    'back-three',
                    collection: 'back',
                  ),
                ),
              );
            }
          }
        }
        expect(
          await done.timeout(const Duration(seconds: 2)),
          issue == 'none' ? 2 : null,
        );
        expect(b.calls.every((c) => c.$1 == 'browse'), isTrue);
        expect(r.listIdentity, isNot(same(old)));
        if (issue == 'none') {
          expect(r.listScrollLocation, same(offset));
          expect(r.missingLibraryCovers, 0);
          for (final i in [5, 9]) {
            final row = r.libraryRows[i];
            expect(row['position'], isNull);
            expect(r.thumbnail(row), jpg);
            expect(r.thumbnail({...row, 'id': 'ui:fake'}), isNull);
            expect(r.thumbnail({...row, 'rowKey': 'f' * 32}), isNull);
          }
        } else {
          expect(r.listScrollLocation, isNot(same(offset)));
          if (r.libraryRows.length > 5) {
            expect(r.thumbnail(r.libraryRows[5]), isNull);
          }
        }
      },
    );
  }
  for (final conflict in [false, true]) {
    test(
      'Back to a later playlist viewport restores only unambiguous positions ($conflict)',
      () async {
        final b = _Bridge();
        final r = Remote(b)
          ..accept(apple(frame: _page('list', count: 8, end: false)));
        addTearDown(r.dispose);
        await r.enterTab(1);
        Json window(String name, {int? offset}) {
          final data = _page(name, count: 8, end: false)
            ..['previousId'] = 'ui:$name:previous';
          for (var i = 0; i < 8; i++) {
            final row = data['items'][i];
            row['rowKey'] = (i + 8).toRadixString(16).padLeft(32, '0');
            row['title'] = 'More $i';
            if (offset == null) {
              row.remove('position');
            } else {
              row['position'] = i + offset;
            }
          }
          return data;
        }

        r.userScrolled(1);
        final more = r.extendLibrary();
        final second = window('more', offset: 8)
          ..['page'] = 1
          ..['nextPage'] = 2
          ..['collectionId'] = 'list'
          ..['requestedParent'] = 'ui:list:scroll';
        second['items'][5].addAll({'thumbKey': hash, 'thumb': encoded});
        r.accept(apple(frame: second));
        await more;
        expect(r.thumbnail(r.libraryRows[13]), jpg);
        if (conflict) {
          r.accept(apple(frame: window('moved', offset: 10)));
        }
        final back = window('back')..['requestedParent'] = 'ui:detail:back';
        r.accept(apple(frame: back));
        expect(r.fromBeginning, isFalse);
        expect(r.thumbnail(r.libraryRows[5]), conflict ? null : jpg);
        expect(r.libraryRows[5]['position'], isNull);
      },
    );
  }

  test(
    'scrolling forward then rewinding before opening a playlist keeps the first page proof',
    () async {
      final b = _Bridge();
      final list = _page('list', count: 8, end: false);
      list['items'][5].addAll({'thumbKey': hash, 'thumb': encoded});
      final r = Remote(b)..accept(apple(frame: list));
      addTearDown(r.dispose);
      await r.enterTab(1);
      r.userScrolled(1);
      final reading = r.extendLibrary();
      final next =
          _page('page2', count: 8, end: false, parent: 'ui:list:scroll')
            ..['page'] = 1
            ..['collectionId'] = 'list'
            ..['nextPage'] = 2
            ..['previousId'] = 'ui:page2:previous';
      for (var i = 0; i < 8; i++) {
        final row = next['items'][i];
        row['title'] = 'Track ${i + 8}';
        row['rowKey'] = (i + 8).toRadixString(16).padLeft(32, '0');
        row['position'] = i + 8;
      }
      r.accept(apple(frame: next));
      await reading;
      expect(r.libraryRows, hasLength(16));
      final opening = r.activateRow(r.listIdentity!, 7, r.libraryRows[7]);
      expect(b.calls.last.$2['parent'], 'ui:page2:previous');
      final again = _page(
        'rewound',
        count: 8,
        end: false,
        parent: 'ui:page2:previous',
      )..['collectionId'] = 'list';
      r.accept(apple(frame: again));
      await opening;
      expect(b.calls.last.$2['parent'], 'ui:rewound:7');
      final detail = _page('detail', section: '', parent: 'ui:rewound:7')
        ..['title'] = 'Track 7'
        ..['thumbKey'] = hash
        ..['thumb'] = encoded;
      r.accept(apple(frame: detail));
      await r.back();
      final back = _page(
        'back',
        count: 8,
        end: false,
        parent: 'ui:detail:back',
      );
      for (final row in back['items']) {
        row.remove('position');
      }
      r.accept(apple(frame: back));
      expect(r.thumbnail(r.libraryRows[5]), jpg);
      expect(r.thumbnail(r.libraryRows[7]), jpg);
      expect(r.libraryRows[7]['position'], isNull);
      expect(b.calls.every((c) => c.$1 == 'browse'), isTrue);
    },
  );

  for (final why in [
    'same order',
    'moved',
    'new label',
    'duplicate',
    'wrong source',
    'partial positions',
    'new player',
    'different page size',
    'changed end',
    'cleared',
  ]) {
    test('Back may omit playlist positions, $why', () async {
      final b = _Bridge();
      final list = _page('list', count: 8);
      list['items'][5].addAll({'thumbKey': hash, 'thumb': encoded});
      final r = Remote(b)..accept(apple(frame: list));
      addTearDown(r.dispose);
      await r.enterTab(1);
      expect(r.thumbnail(r.libraryRows[5]), jpg);
      await r.activateRow(r.listIdentity!, 6, r.libraryRows[6]);
      final detail = _page('detail', section: '', parent: 'ui:list:6')
        ..['title'] = 'Track 6'
        ..['thumbKey'] = hash
        ..['thumb'] = encoded;
      r.accept(apple(frame: detail));
      expect(r.collectionCover, jpg);
      await r.back();
      if (why == 'cleared') await r.clearCovers();
      final back = _page(
        'back',
        count: why == 'different page size' ? 7 : 8,
        end: why != 'changed end',
        parent: 'ui:detail:back',
      );
      final items = back['items'];
      for (final row in items) {
        row.remove('position');
      }
      if (why == 'moved') {
        final tmp = items[2];
        items[2] = items[3];
        items[3] = tmp;
      }
      if (why == 'new label') items[1]['rowKey'] = 'e' * 32;
      if (why == 'duplicate') items[1]['rowKey'] = items[2]['rowKey'];
      if (why == 'partial positions') items[0]['position'] = 0;
      if (why == 'wrong source') back['scopeSource'] = Remote.mango;
      r.accept(apple(frame: back, scope: why == 'new player' ? other : player));
      expect(r.libraryRows[6]['position'], isNull);
      expect(r.thumbnail(r.libraryRows[5]), why == 'same order' ? jpg : null);
      expect(r.thumbnail(r.libraryRows[6]), why == 'same order' ? jpg : null);
      expect(r.thumbnail({...r.libraryRows[6], 'id': 'fake'}), isNull);
      expect(b.calls.every((c) => c.$1 == 'browse'), isTrue);
    });
  }

  test(
    'finds missing playlist pictures by checked header without playing',
    () async {
      final b = _Bridge();
      final r = Remote(b)..accept(apple(frame: _page('list', count: 2)));
      addTearDown(r.dispose);
      await r.enterTab(1);
      expect(r.missingLibraryCovers, 2);
      final done = r.findLibraryCovers(r.listLocation!);
      await _tick();
      for (var i = 0; i < 2; i++) {
        expect(b.calls.last.$2['section'], 'Playlists');
        r.accept(apple(frame: _page('fresh$i', count: 2)));
        await _tick();
        final id = 'ui:fresh$i:$i';
        expect(b.calls.last.$2['parent'], id);
        final detail = _page('detail$i', section: '', parent: id)
          ..['title'] = 'Track $i';
        if (i == 1) detail.addAll({'thumbKey': hash, 'thumb': encoded});
        r.accept(apple(frame: detail));
        await _tick();
      }
      r.accept(apple(frame: _page('end', count: 2)));
      expect(await done, 1);
      expect(r.thumbnail(r.libraryRows[0]), isNull);
      expect(r.thumbnail(r.libraryRows[1]), jpg);
      expect(b.calls.map((c) => c.$1), List.filled(5, 'browse'));
    },
  );

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      '$platform playlist cover action asks before navigating, and Stop ends the batch',
      (t) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        t.view.physicalSize = const Size(320, 690);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final b = _Bridge();
        final r = Remote(b);
        await t.pumpWidget(DX340App(remote: r));
        await t.pumpAndSettle();
        r.accept(apple(frame: _page('first', count: 8)));
        await t.tap(find.text('Library').last);
        await t.pumpAndSettle();
        b.calls.clear();
        final action = platform == TargetPlatform.iOS
            ? find.byWidgetPredicate(
                (w) => w is Icon && w.semanticLabel == 'Find missing covers',
              )
            : find.byTooltip('Find missing covers');
        await t.tap(action);
        await t.pumpAndSettle();
        expect(find.textContaining('can wake the player'), findsOneWidget);
        expect(find.textContaining('up to 4 playlists'), findsOneWidget);
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(b.calls, isEmpty);
        await t.tap(action);
        await t.pumpAndSettle();
        await t.tap(find.text('Find covers'));
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        expect(b.calls.single.$2['section'], 'Playlists');
        expect(r.findingCovers, isTrue);
        await t.tap(find.text('Stop'));
        await t.pump();
        r.accept(apple(frame: _page('second', count: 8)));
        await t.pumpAndSettle();
        expect(r.findingCovers, isFalse);
        expect(b.calls, hasLength(1));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
  test(
    'bounds searches and returns via a fresh playlist ID without selecting tracks',
    () async {
      final (r, b) = await _start(count: 7);
      expect(r.missingLibraryCovers, 4);
      final location = r.listLocation!;
      final done = r.findLibraryCovers(location);
      await _tick();
      expect(r.findingCovers, isTrue);
      expect(await r.findLibraryCovers(location), isNull);
      expect(b.calls.single.$2['section'], 'Songs');
      r.accept(apple(frame: _page('songs', section: 'Songs')));
      await _tick();
      for (var i = 0; i < 4; i++) {
        expect(b.calls.last.$2['songQuery'], 'Track $i');
        expect(b.calls.last.$2['parent'], 'ui:search-songs');
        r.accept(
          apple(
            frame: _page('found$i', section: 'Songs', search: 'Track $i'),
          ),
        );
        await _tick();
      }
      await _return(r, b, count: 7);
      expect(await done, 4);
      expect(r.findingCovers, isFalse);
      expect(r.missingLibraryCovers, 3);
      for (var i = 0; i < 7; i++) {
        expect(r.thumbnail(r.libraryRows[i]), i < 4 ? jpg : null);
      }
      expect(b.calls, hasLength(7));
      expect(b.calls.every((c) => c.$1 == 'browse'), isTrue);
      expect(await r.findLibraryCovers(location), isNull);
    },
  );

  for (final extra in ['another artist', 'live version', 'same song']) {
    test('a playlist search containing $extra checks the full label', () async {
      final (r, b) = await _start();
      final done = r.findLibraryCovers(r.listLocation!);
      await _tick();
      r.accept(apple(frame: _page('songs', section: 'Songs')));
      await _tick();
      final page = _page('hit', section: 'Songs', search: 'Track 0', count: 2);
      final items = page['items'] as List;
      items[1]['title'] = extra == 'live version'
          ? 'Track 0 (Live)'
          : 'Track 0';
      if (extra == 'another artist') items[1]['subtitle'] = 'Second artist';
      items[0]['position'] = 1;
      items[1]['position'] = 0;
      page['items'] = items.reversed.toList();
      r.accept(apple(frame: page));
      await _tick();
      await _return(r, b);
      expect(await done, extra == 'same song' ? 0 : 1);
      expect(
        r.thumbnail(r.libraryRows.single),
        extra == 'same song' ? null : jpg,
      );
      expect(b.calls.map((c) => c.$1), List.filled(4, 'browse'));
    });
  }
  for (final why in [
    'ambiguous',
    'partial',
    'wrong artist',
    'truncated title',
    'unknown hash',
    'invalid thumb',
  ]) {
    test('saves nothing when the search is $why', () async {
      final (r, b) = await _start();
      final done = r.findLibraryCovers(r.listLocation!);
      await _tick();
      r.accept(apple(frame: _page('songs', section: 'Songs')));
      await _tick();
      final result = _page(
        'hit',
        section: 'Songs',
        search: 'Track 0',
        count: why == 'ambiguous' ? 2 : 1,
        end: why != 'partial',
      );
      final row = result['items'][0];
      if (why == 'ambiguous') result['items'][1]['title'] = 'Track 0';
      if (why == 'wrong artist') row['subtitle'] = 'Different';
      if (why == 'truncated title') row['title'] = 'Track';
      if (why == 'unknown hash') row['rowKey'] = 'unverified';
      if (why == 'invalid thumb') row['thumb'] = 'AA==';
      r.accept(apple(frame: result));
      await _tick();
      await _return(r, b);
      expect(await done, 0);
      expect(r.thumbnail(r.libraryRows.first), isNull);
    });
  }

  test(
    'does not assume recording identity for repeated titles and unpositioned rows',
    () async {
      final (r, b) = await _start(
        count: 3,
        change: (page) {
          page['items'][1]['title'] = 'Track 0';
          page['items'][2].remove('position');
        },
      );
      expect(r.missingLibraryCovers, 0);
      expect(await r.findLibraryCovers(r.listLocation!), isNull);
      expect(b.calls, isEmpty);
    },
  );

  for (final why in [
    'stop',
    'another player',
    'wrong reply',
    'lost approval',
    'changed epoch',
    'disabled previews',
  ]) {
    test(
      'stops on $why before another search or opening a collection',
      () async {
        final (r, b) = await _start(count: 2);
        final parent = CoverStore.slot('Playlists', _page('list')['items'][0]);
        final slot = CoverStore.playlistTrackSlot(parent, r.libraryRows.first);
        final done = r.findLibraryCovers(r.listLocation!);
        await _tick();
        r.accept(apple(frame: _page('songs', section: 'Songs')));
        await _tick();
        expect(b.calls, hasLength(2));
        if (why == 'stop') r.stopFindingCovers();
        final result = _page('hit', section: 'Songs', search: 'Track 0');
        if (why == 'wrong reply') result['requestedParent'] = 'ui:elsewhere';
        if (why == 'changed epoch') result['scopeEpoch'] = 'new';
        r.accept(
          apple(
            frame: result,
            scope: why == 'another player' ? other : player,
            authorized: why != 'lost approval',
            covers: why != 'disabled previews',
          ),
        );
        expect(await done.timeout(const Duration(seconds: 2)), isNull);
        expect(b.calls, hasLength(2));
        expect(r.covers.lookup(player, '', slot: slot), isNull);
        expect(r.findingCovers, isFalse);
      },
    );
  }

  test('a moved playlist cannot be opened using the old identity', () async {
    final (r, b) = await _start();
    int warnings = 0;
    final done = r.findLibraryCovers(
      r.listLocation!,
      onInterrupted: () => warnings++,
    );
    await _tick();
    r.accept(apple(frame: _page('songs', section: 'Songs')));
    await _tick();
    r.accept(
      apple(
        frame: _page('hit', section: 'Songs', search: 'Track 0'),
      ),
    );
    await _tick();
    final moved = _page('fresh');
    moved['items'][0]['position'] = 7;
    r.accept(apple(frame: moved));
    expect(await done, isNull);
    expect(warnings, 1);
    expect(b.calls.last.$2['section'], 'Playlists');
    expect(b.calls, hasLength(3));
  });
}
