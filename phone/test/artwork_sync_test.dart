import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dx340_phone/cover_store.dart';
import 'package:dx340_phone/main.dart' show DapRemoteApp;
import 'package:dx340_phone/remote.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apple_library_test.dart' show apple;
import 'continuous_library_test.dart' show assisted;
import 'cover_store_test.dart' show digest, variant, player, other;
import 'remote_test.dart' show FakeBridge;

class _Bridge extends FakeBridge {
  _Bridge([this.directory]);
  final String? directory;
  void Function(Json request)? reply;
  final requests = <Json>[];

  @override
  Future<dynamic> call(String method, [Json args = const {}]) async {
    if (method == 'coverCacheDirectory') return directory;
    if (method == 'browse') {
      requests.add(args);
      if (reply case final f?) scheduleMicrotask(() => f(args));
    }
    return super.call(method, args);
  }
}

Json _image(int number) {
  final data = variant(number);
  return {'thumbKey': digest(data), 'thumb': base64Encode(data)};
}

Json _frame(
  String section,
  String revision,
  List<int> positions, {
  String? from,
  int page = 0,
  bool more = false,
  Set<int> gaps = const {},
  String? query,
  String? playlist,
  bool search = false,
}) {
  final tracks = section.isEmpty || section == 'Songs';
  final f = assisted(
    revision,
    page,
    positions,
    from: from,
    folders: !tracks,
    end: !more,
    collection: playlist ?? section,
  );
  f.addAll({
    if (section.isNotEmpty) 'appleSection': section,
    'appleLayout': tracks ? 'tracks' : section.toLowerCase(),
    'title': playlist ?? section,
    'scopeSource': Remote.appleMusic,
    'scopeEpoch': 'live-${Remote.appleMusic}',
    if (search || query != null) 'appleSongSearch': true,
    'appleSongQuery': ?query,
    'atEnd': false,
  });
  final rows = objects(f['items']);
  f['items'] = rows;
  for (final row in rows) {
    final i = row['position'] as int;
    row['rowKey'] = i.toRadixString(16).padLeft(32, '0');
    if (!gaps.contains(i)) row.addAll(_image(i));
  }
  return f;
}

Future<Remote> _start(_Bridge b) async {
  final r = Remote(b);
  addTearDown(r.dispose);
  r.accept(apple(frame: _frame('Playlists', 'initial', [4])));
  await r.enterTab(1);
  await r.covers.settled;
  b.calls.clear();
  expect(r.canSyncArtwork, isTrue);
  return r;
}

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void _readOnly(_Bridge b) {
  for (final (op, args) in b.calls) {
    expect(op, 'browse');
    expect(
      args.keys,
      everyElement(
        isIn([
          'section',
          'parent',
          'page',
          'knownCovers',
          'songQuery',
          'artworkSync',
        ]),
      ),
    );
    expect(args['knownCovers'], isA<List>());
    expect(args['artworkSync'], isTrue);
    expect(args['section'] == null, args['parent'] != null);
    if (args['songQuery'] != null) expect(args['parent'], 'ui:search-songs');
  }
}

void main() {
  for (final kind in [
    'single',
    'other identity',
    'conflict',
    'already visible',
  ]) {
    test(
      'Playlist can reuse a uniquely repaired Songs preview, $kind',
      () async {
        final dir = await Directory.systemTemp.createTemp('art-repair-');
        addTearDown(() => dir.delete(recursive: true));
        final b = _Bridge(dir.path);
        final r = await _start(b);
        final list = _frame('Playlists', 'first', [0]);
        final songs = _frame(
          'Songs',
          'songs',
          [70, 71],
          gaps: {71},
          search: true,
        );
        final filtered = _frame(
          'Songs',
          'filter',
          [71],
          from: 'ui:search-songs',
          query: 'Track 71',
        );
        final result = filtered['items'][0] as Json;
        final detail = _frame(
          '',
          'inside',
          [71, 72],
          from: 'ui:again:0',
          playlist: 'Track 0',
          gaps: {71},
        )..addAll(_image(92));
        final target = detail['items'][0] as Json;
        result['position'] = 0;
        target['position'] = 3;
        if (kind == 'other identity') target['rowKey'] = '3' * 32;
        if (kind == 'already visible') target.addAll(_image(628));
        if (kind == 'conflict') result['rowKey'] = '5' * 32;
        final pages = [
          list,
          songs,
          filtered,
          _frame(
            'Songs',
            'clear',
            [70, 71],
            gaps: {71},
            from: 'ui:search-songs',
            search: true,
          ),
          _frame('Playlists', 'again', [0]),
          detail,
          _frame('Albums', 'albums', []),
          _frame('Artists', 'artists', []),
        ];
        b.reply = (q) => r.accept(apple(frame: pages.removeAt(0)));
        expect(await r.syncArtwork(r.artworkGesture), isTrue);
        expect(b.requests, hasLength(8));
        expect(pages, isEmpty);
        _readOnly(b);
        final folder = CoverStore.slot('Playlists', list['items'][0] as Json);
        final song = CoverStore.slot('Songs', songs['items'][1] as Json);
        final track = CoverStore.playlistTrackSlot(folder, target);
        final offline = CoverStore(() async => dir.path);
        await offline.start();
        expect(
          offline.lookup(player, '', slot: song),
          kind == 'conflict' ? null : variant(71),
        );
        expect(
          offline.lookup(player, '', slot: track),
          kind == 'single'
              ? variant(71)
              : kind == 'already visible'
              ? variant(628)
              : null,
        );
        expect(offline.lookup(other, '', slot: track), isNull);
        expect(
          r.artworkProgress?.gaps,
          kind == 'other identity'
              ? 1
              : kind == 'conflict'
              ? 2
              : 0,
        );
      },
    );
  }
  for (final sample in [
    'real layouts',
    'different source',
    'different destination',
    'Unicode',
    'reversed',
    'duplicated song',
    'duplicated track',
    'disabled track',
    'other artist',
    'incoming image',
  ]) {
    test('Playlist pairs verified Apple layout keys only, $sample', () async {
      final directory = await Directory.systemTemp.createTemp(
        'artwork-layout-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final b = _Bridge(directory.path);
      final r = await _start(b);
      final root = _frame('Playlists', 'root', [0]);
      final songs = _frame('Songs', 'list', [17, 18]);
      final detail = _frame(
        '',
        'tracks',
        [17, 20],
        from: 'ui:new:0',
        playlist: 'Track 0',
        gaps: {17},
      )..addAll(_image(92));
      final original = songs['items'][0] as Json;
      final target = detail['items'][0] as Json;
      // Fixed examples from the Kotlin LibraryViewport key contract.
      original['rowKey'] = 'e4382d1510887f0db58ba98c8900a9f4';
      target['rowKey'] = '097beb49b76ee28a8ddc90e82b5ac2fc';
      target['position'] = 1;
      switch (sample) {
        case 'different source':
          original['rowKey'] = '4' * 32;
        case 'different destination':
          target['rowKey'] = '5' * 32;
        case 'Unicode':
          original['title'] = target['title'] = '測試 🎧';
          original['rowKey'] = 'bd5c3010b2c5f196c8fb3b3741540bcc';
          target['rowKey'] = '8b9d9b1edd76e663409d2cc05c21d3cc';
        case 'reversed':
          final old = target['rowKey'];
          target['rowKey'] = original['rowKey'];
          original['rowKey'] = old;
        case 'duplicated song':
          songs['items'][1]['title'] = original['title'];
        case 'duplicated track':
          detail['items'][1]['title'] = target['title'];
        case 'disabled track':
          target['playable'] = false;
        case 'other artist':
          target['subtitle'] = 'Guest';
        case 'incoming image':
          target.addAll(_image(61));
      }
      final pages = [
        root,
        songs,
        _frame('Playlists', 'new', [0]),
        detail,
        _frame('Albums', 'albums', []),
        _frame('Artists', 'artists', []),
      ];
      b.reply = (q) => r.accept(apple(frame: pages.removeAt(0)));
      expect(await r.syncArtwork(r.artworkGesture), isTrue);
      expect(b.requests, hasLength(6));
      expect(pages, isEmpty);
      _readOnly(b);
      final offline = CoverStore(() async => directory.path);
      await offline.start();
      final folder = CoverStore.slot('Playlists', root['items'][0] as Json);
      final slot = CoverStore.playlistTrackSlot(folder, target);
      final match = const {'real layouts', 'Unicode'}.contains(sample);
      expect(
        r.artworkProgress?.gaps,
        match || sample == 'incoming image' ? 0 : 1,
      );
      expect(
        offline.lookup(player, '', slot: slot),
        match
            ? variant(17)
            : sample == 'incoming image'
            ? variant(61)
            : null,
      );
      expect(offline.lookup(other, '', slot: slot), isNull);
    });
  }
  for (final variation in [
    'disabled',
    'artist missing',
    'bad key',
    'folder',
    'incomplete anchor',
    'no overlap',
    'changed on return',
    'restored after change',
  ]) {
    test('Playlist keeps later verified rows with $variation', () async {
      final dir = await Directory.systemTemp.createTemp('track-context-');
      addTearDown(() => dir.delete(recursive: true));
      Future<void> check(bool cold) async {
        final b = _Bridge(dir.path);
        final r = await _start(b);
        var serial = 0, steps = 0;
        final valid = const {
          'disabled',
          'artist missing',
          'restored after change',
        }.contains(variation);
        final changed = cold && variation == 'restored after change';
        final probe = valid && !changed;
        int? gapOnReturn;
        b.reply = (q) {
          if (q['section'] case final String section) {
            final data = _frame(section, 's${serial++}', [
              if (section == 'Playlists') 0,
            ]);
            r.accept(apple(frame: data));
            return;
          }
          final count = steps++;
          final page = [0, 1, 2, 3, 2][count];
          final back = count == 4;
          if (back) gapOnReturn = r.artworkProgress?.gaps;
          final ids = [
            for (int i = page * 4 + 1; i <= page * 4 + 5; i++)
              if (variation != 'no overlap' || page != 1 || i != 5) i,
          ];
          final data = _frame(
            '',
            'd$count',
            ids,
            from: q['parent'] as String,
            page: page,
            more: page != 3,
            playlist: 'Track 0',
            gaps: {
              if (!back || changed) 10,
              if (!back && cold) 11,
              if (back && cold) 11,
            },
          );
          final rows = data['items'] as List<Json>;
          if (page == 0) {
            data.addAll(_image(71));
          } else {
            for (final row in rows) {
              row.remove('position');
            }
          }
          for (final row in rows) {
            if (row['title'] == 'Track 7' ||
                (variation == 'incomplete anchor' &&
                    row['title'] == 'Track 9')) {
              switch (variation) {
                case 'bad key':
                  row['rowKey'] = '';
                case 'folder':
                  row['browsable'] = true;
                case 'artist missing':
                  row['subtitle'] = '';
                default:
                  row['playable'] = false;
              }
              if (changed) row['title'] = 'Title changed';
            }
          }
          if (back && variation == 'changed on return') {
            rows[1]['subtitle'] = 'Changed';
          }
          r.accept(apple(frame: data));
        };
        final ok = await r.syncArtwork(r.artworkGesture);
        await r.covers.settled;
        if (variation == 'changed on return') {
          expect(ok, isFalse);
          expect(steps, 5);
          return;
        }
        if (variation == 'bad key' || variation == 'folder') {
          expect(steps, lessThanOrEqualTo(4));
          return;
        }
        expect(ok, isTrue);
        if (!valid) {
          expect(steps, 4);
          expect(r.artworkProgress?.gaps, 1);
        } else if (probe) {
          expect(r.artworkProgress?.gaps, 0);
          expect(gapOnReturn, cold ? isNull : 1);
          expect(steps, cold ? 4 : 5);
        } else {
          expect(gapOnReturn, 2);
          expect(r.artworkProgress?.gaps, 2);
        }
        _readOnly(b);
      }

      await check(false);
      if ([
        'disabled',
        'artist missing',
        'restored after change',
      ].contains(variation)) {
        await check(true);
      }
    });
  }

  for (final mode in [
    'same',
    'changed prefix',
    'changed return',
    'broken overlap',
    'missing edge',
    'mixed positions',
    'other parent',
    'duplicate',
    'unconfirmed first',
    'short final window',
    'changed last row',
  ]) {
    test('Unnumbered playlist matches a complete revisit with $mode', () async {
      final dir = await Directory.systemTemp.createTemp('no-position-art-');
      addTearDown(() => dir.delete(recursive: true));
      for (final cold in [false, true]) {
        final b = _Bridge(dir.path);
        final r = await _start(b);
        int serial = 0, reads = 0;
        int? missingAtTurn;
        b.reply = (request) {
          if (request['section'] case final String section) {
            final data = _frame(section, 'grid${serial++}', [
              if (section == 'Playlists') 0,
            ]);
            if (mode == 'other parent' && cold && section == 'Playlists') {
              data['items'][0]['rowKey'] = 'b' * 32;
            }
            r.accept(apple(frame: data));
            return;
          }
          final step = reads++;
          final short =
              mode == 'short final window' || mode == 'changed last row';
          final pages = short ? [0, 1, 2, 3, 2, 1] : [0, 1, 2, 1];
          final page = pages[step];
          final back = step > (short ? 3 : 2);
          if (back) missingAtTurn = r.artworkProgress?.gaps;
          if (mode == 'same' && cold && page == 2) {
            expect(r.thumbnail(r.libraryRows[6]), variant(7));
          }
          final ids = page == 3
              ? [11, 12, 13]
              : [
                  for (int n = 1 + page * 4; n <= 5 + page * 4; n++)
                    if (!(mode == 'broken overlap' && page == 1 && n == 5)) n,
                ];
          final data = _frame(
            '',
            'd$step',
            ids,
            from: request['parent'] as String,
            page: page,
            more: page < (short ? 3 : 2),
            playlist: 'Track 0',
            gaps: {if (!back || cold) 7},
          );
          if (page == 0) data.addAll(_image(71));
          for (final row in data['items'] as List<Json>) {
            if (mode != 'mixed positions' || row['title'] != 'Track 2') {
              row.remove('position');
            }
          }
          if (mode == 'changed last row' && page == 3) {
            data['items'][2]['subtitle'] = 'Changed';
          }
          if (mode == 'unconfirmed first' && page == 0) {
            data['previousId'] = 'ui:earlier:0';
          }
          if (mode == 'missing edge' && page == 1) data.remove('previousId');
          if (mode == 'changed prefix' && cold && page == 0) {
            data['items'][0]['subtitle'] = 'Other';
          }
          if (mode == 'changed return' && back) {
            data['items'][2]['rowKey'] = 'e' * 32;
          }
          if (mode == 'duplicate' && page == 1) {
            data['items'][1]['title'] = 'Track 7';
            data['items'][1]['rowKey'] = data['items'][2]['rowKey'];
          }
          r.accept(apple(frame: data));
        };
        final result = await r.syncArtwork(r.artworkGesture);
        await r.covers.settled;
        _readOnly(b);
        if (mode == 'changed return') {
          expect(result, isFalse);
          expect(missingAtTurn, 1);
          break;
        }
        if (mode == 'changed last row') {
          expect(result, isFalse);
          expect(reads, 4);
          expect(missingAtTurn, isNull);
          break;
        }
        if (mode == 'unconfirmed first') {
          expect(result, isFalse);
          expect(reads, 1);
          break;
        }
        expect(result, isTrue);
        final qualified = [
          'same',
          'changed prefix',
          'other parent',
          'short final window',
        ].contains(mode);
        final short = mode == 'short final window';
        final restored = (mode == 'same' || short) && cold;
        expect(
          reads,
          short ? (cold ? 4 : 6) : (qualified && !restored ? 4 : 3),
        );
        expect(missingAtTurn, qualified && !restored ? 1 : null);
        expect(
          r.artworkProgress?.gaps,
          qualified && (!cold || restored) ? 0 : 1,
        );
      }
    });
  }

  test(
    'Confirmed pass recovers a playlist header, exact song and playlist tracks after restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('artwork-sync');
      addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir.path);
      final r = await _start(b);
      final list = _frame('Playlists', 'first', [0], gaps: {0});
      final songs = _frame('Songs', 'all', [70, 71], gaps: {71}, search: true);
      final tracks = _frame(
        '',
        'tracks',
        [23, 24],
        from: 'ui:again:0',
        playlist: 'Track 0',
      )..addAll(_image(9));
      final pages = [
        list,
        _frame('Playlists', 'fresh', [0], gaps: {0}),
        _frame('', 'detail', [23], from: 'ui:fresh:0', playlist: 'Track 0')
          ..addAll(_image(9)),
        songs,
        _frame(
          'Songs',
          'filter',
          [71],
          from: 'ui:search-songs',
          query: 'Track 71',
        ),
        _frame(
          'Songs',
          'clear',
          [70, 71],
          gaps: {71},
          from: 'ui:search-songs',
          search: true,
        ),
        _frame('Playlists', 'again', [0], gaps: {0}),
        tracks,
        _frame('Albums', 'albums', [13]),
        _frame('Artists', 'artists', [36]),
      ];
      b.reply = (args) {
        final frame = pages.removeAt(0);
        r.accept(apple(frame: {'loading': true}));
        r.accept(apple(frame: frame));
      };
      expect(b.calls, isEmpty);
      expect(await r.syncArtwork(r.artworkGesture), isTrue);
      expect(pages, isEmpty);
      expect(r.artworkBookmark, isNull);
      expect(r.artworkProgress?.total, 7);
      expect(r.artworkProgress?.gaps, 0);
      expect(r.artworkTemporary, isFalse);
      _readOnly(b);
      expect(
        b.requests.map(
          (arg) => arg['section'] ?? arg['songQuery'] ?? arg['parent'],
        ),
        [
          'Playlists',
          'Playlists',
          'ui:fresh:0',
          'Songs',
          'Track 71',
          '',
          'Playlists',
          'ui:again:0',
          'Albums',
          'Artists',
        ],
      );
      final same = CoverStore(() async => dir.path);
      await same.start();
      final folder = CoverStore.slot('Playlists', list['items'][0] as Json);
      expect(
        same.lookup(player, '', slot: same.detailSlot(player, folder, '')),
        variant(9),
      );
      final song = CoverStore.slot('Songs', songs['items'][1] as Json);
      expect(same.lookup(player, '', slot: song), variant(71));
      expect(same.lookup(other, '', slot: song), isNull);
      expect(
        same.lookup(
          player,
          '',
          slot: CoverStore.playlistTrackSlot(
            folder,
            tracks['items'][1] as Json,
          ),
        ),
        variant(24),
      );
    },
  );

  test(
    'Reverse page fills hidden songs, counts each position once and uses fresh controls',
    () async {
      final b = _Bridge();
      final r = await _start(b);
      final pages = [
        _frame('Playlists', 'top', []),
        _frame('Songs', 'a', [1, 2, 3, 4], more: true, gaps: {4}),
        _frame(
          'Songs',
          'b',
          [5, 6, 7, 8],
          from: 'ui:a:scroll',
          page: 1,
          more: true,
        ),
        _frame('Songs', 'c', [7, 8, 9, 10], from: 'ui:b:scroll', page: 2),
        _frame(
          'Songs',
          'd',
          [3, 4, 5, 6],
          from: 'ui:c:previous',
          page: 1,
          more: true,
        ),
        _frame('Albums', 'album', [44]),
        _frame('Artists', 'artist', [55]),
      ];
      b.reply = (_) => r.accept(apple(frame: pages.removeAt(0)));
      expect(await r.syncArtwork(r.artworkGesture), isTrue);
      expect(pages, isEmpty);
      expect(r.artworkProgress?.total, 12);
      expect(r.artworkProgress?.gaps, 0);
      expect(b.requests[4]['parent'], 'ui:c:previous');
      _readOnly(b);
      expect(r.artworkTemporary, isTrue);
    },
  );

  // Synthetic labels and JPEGs, using the measured page geometry only.
  // Each pair gives the first numbered row and the visible pictures.
  const overviewForward = [
    (0, 'xxxxx---'),
    (8, 'xxxxx---'),
    (15, '-xxxxx--'),
    (23, '-xxxx---'),
    (31, 'xxxxx---'),
    (38, '-xxxxx--'),
    (46, '-xxxxx--'),
    (54, '-xxxx---'),
    (62, 'xxxxx---'),
    (69, '-xxxxx--'),
    (77, '-xxxxx--'),
    (85, 'xxxxx---'),
    (93, 'xxxxx---'),
    (100, '-xxxxx--'),
    (102, '-xxxxx'),
  ];
  const overviewBack = [
    (94, '-xxxxx---'),
    (87, 'xxxxx---'),
    (79, '-xxxx---'),
    (71, '-xxxxx--'),
    (64, 'xxxxx---'),
    (56, 'xxxxx---'),
    (48, '-xxxx---'),
    (40, '-xxxxx--'),
    (33, 'xxxxx---'),
    (25, 'xxxxx---'),
    (17, '-xxxxx--'),
    (9, '-xxxxx--'),
    (2, 'xxxxx---'),
    (0, 'xxxxx---'),
  ];

  test(
    'The 108-playlist layout recovers 24 more covers on the return scroll',
    () async {
      final b = _Bridge();
      final r = await _start(b);
      var reads = 0;
      int? before;
      String? action;
      b.reply = (q) {
        if (q['section'] != null && reads > 0) {
          action = r.artworkActivity;
          r.stopArtworkSync();
          return;
        }
        if (reads == overviewForward.length) before = r.artworkProgress?.gaps;
        final (start, mask) = [...overviewForward, ...overviewBack][reads];
        final positions = List.generate(mask.length, (i) => start + i);
        final page = _frame(
          'Playlists',
          'view${reads++}',
          positions,
          page: q['page'] as int? ?? 0,
          more: reads != overviewForward.length,
          from: q['parent'] as String?,
          gaps: positions.where((p) => mask[p - start] == '-').toSet(),
        );
        r.accept(apple(frame: page));
      };
      expect(await r.syncArtwork(r.artworkGesture), isFalse);
      expect(before, 38);
      expect(action, 'Playlist covers 1 of 14');
      expect(r.artworkProgress?.total, 108);
      expect(r.artworkProgress?.gaps, 14);
      expect(r.artworkProgress?.stage, ArtworkStage.headers);
      _readOnly(b);
    },
  );

  test(
    'Confirm cold Resume at playlist 53 and keep identically named tracks in all 108 folders separate',
    () async {
      final dir = await Directory.systemTemp.createTemp('playlist-resume-');
      addTearDown(() => dir.delete(recursive: true));
      final slots = <int, String>{};
      final tracks = <String, int>{};
      final visited = <int>[];
      final headers = <int>{};
      var revision = 0;
      void respond(_Bridge bridge, Remote remote, {bool interrupt = false}) {
        var section = '';
        final controls = <String, int>{};
        bridge.reply = (request) {
          final id = 'page${revision++}';
          section = request['section'] as String? ?? section;
          final parent = request['parent'] as String?;
          final page = request['page'] as int? ?? 0;
          late Json frame;
          if (section != 'Playlists') {
            frame = _frame(section, id, []);
          } else if (controls[parent] case final int folder) {
            // Each new folder has identical track identities but different art.
            frame = _frame(
              '',
              id,
              [0, 1, 2, 3],
              from: parent,
              playlist: 'Track $folder',
            )..addAll(_image(1000 + folder));
            if (remote.artworkProgress?.stage == ArtworkStage.headers) {
              headers.add(folder);
              for (final row in frame['items'] as List<Json>) {
                row.remove('thumb');
                row.remove('thumbKey');
              }
            } else {
              visited.add(folder);
              for (final row in frame['items'] as List<Json>) {
                final code = 2000 + 4 * folder + (row['position'] as int);
                tracks[CoverStore.playlistTrackSlot(slots[folder]!, row)] =
                    code;
                row.addAll(_image(code));
              }
              if (interrupt && folder == 52) remote.stopArtworkSync();
            }
            controls.clear();
          } else {
            final (start, mask) = parent?.endsWith(':previous') == true
                ? overviewBack[overviewBack.length - 1 - page]
                : overviewForward[page];
            final positions = List.generate(mask.length, (i) => i + start);
            frame = _frame(
              'Playlists',
              id,
              positions,
              from: parent,
              page: page,
              more: page + 1 < overviewForward.length,
              gaps: positions.where((p) => mask[p - start] == '-').toSet(),
            );
            controls.clear();
            for (final row in frame['items'] as List<Json>) {
              final position = row['position'] as int;
              slots[position] = CoverStore.slot('Playlists', row);
              controls[row['id'] as String] = position;
            }
          }
          remote.accept(apple(frame: frame));
        };
      }

      final first = _Bridge(dir.path);
      final r = await _start(first);
      respond(first, r, interrupt: true);
      expect(await r.syncArtwork(r.artworkGesture), isFalse);
      await r.covers.settled;
      _readOnly(first);
      expect(headers, hasLength(14));
      expect(visited, List.generate(53, (i) => i));
      expect(r.artworkBookmark?.stage, ArtworkStage.tracks);
      expect(r.artworkBookmark?.index, 52);

      final second = _Bridge(dir.path);
      final next = await _start(second);
      await next.covers.start();
      expect(second.requests, isEmpty);
      expect(next.artworkBookmark?.index, 52);
      final before = next.artworkBookmark!.checked;
      final rechecking = <int>[];
      next.addListener(() {
        if (next.artworkActivity.startsWith('Playlists ·')) {
          rechecking.add(next.artworkProgress!.total);
        }
      });
      respond(second, next);
      expect(await next.syncArtwork(next.artworkGesture), isTrue);
      expect(rechecking, isNotEmpty);
      expect(rechecking, everyElement(before));
      _readOnly(second);
      expect(visited.skip(53), List.generate(56, (i) => 52 + i));
      expect(next.artworkProgress?.total, 540);
      expect(next.artworkProgress?.gaps, 0);
      expect(next.artworkTemporary, isFalse);

      final saved = CoverStore(() async => dir.path);
      await saved.start();
      expect(saved.artworkBookmark(player), isNull);
      expect(slots, hasLength(108));
      expect(tracks, hasLength(432));
      for (final MapEntry(key: position, value: slot) in slots.entries) {
        final detail = saved.detailSlot(player, slot, '');
        final tile = saved.lookup(player, '', slot: slot);
        final header = saved.lookup(player, '', slot: detail);
        if (tile != null) expect(tile, variant(position));
        if (header != null) expect(header, variant(1000 + position));
        expect(header ?? tile, isNotNull, reason: 'folder $position');
      }
      for (final MapEntry(key: slot, value: code) in tracks.entries) {
        expect(saved.lookup(player, '', slot: slot), variant(code));
        expect(saved.lookup(other, '', slot: slot), isNull);
      }
    },
  );

  for (final match in [
    'exact',
    'different hash',
    'other artist',
    'same credit twice',
    'other playlist edition',
    'disabled',
    'no position in Songs',
    'missing jpeg',
    'live image',
  ]) {
    test(
      'A full Songs scan supplies only a verified playlist preview ($match)',
      () async {
        final dir = await Directory.systemTemp.createTemp('artwork-reuse-');
        addTearDown(() => dir.delete(recursive: true));
        final b = _Bridge(dir.path);
        final r = await _start(b);
        final list = _frame('Playlists', 'overview', [0]);
        final songs = _frame('Songs', 'songs', [
          17,
          18,
        ], gaps: match == 'missing jpeg' ? {17} : {});
        final detail = _frame(
          '',
          'tracks',
          [17, 19],
          from: 'ui:fresh:0',
          playlist: 'Track 0',
          gaps: {17},
        )..addAll(_image(991));
        final original = songs['items'][0] as Json;
        final target = detail['items'][0] as Json;
        void duplicate(Json page) {
          final second = page['items'][1] as Json;
          second['title'] = original['title'];
          second['subtitle'] = original['subtitle'];
        }

        switch (match) {
          case 'different hash':
            target['rowKey'] = 'a' * 32;
          case 'other artist':
            target['subtitle'] = 'Another artist';
          case 'same credit twice':
            duplicate(songs);
          case 'other playlist edition':
            duplicate(detail);
          case 'disabled':
            original['playable'] = false;
          case 'no position in Songs':
            original.remove('position');
          case 'live image':
            target.addAll(_image(88));
        }
        // Matching labels alone or a title alone must never link. Position
        // within the playlist can differ from the original song position.
        target['position'] = 1;
        final pages = [
          list,
          songs,
          _frame('Playlists', 'fresh', [0]),
          detail,
          _frame('Albums', 'albums', []),
          _frame('Artists', 'artists', []),
        ];
        b.reply = (q) => r.accept(apple(frame: pages.removeAt(0)));
        expect(await r.syncArtwork(r.artworkGesture), isTrue);
        expect(b.requests, hasLength(6));
        expect(pages, isEmpty);
        final found = match == 'exact' || match == 'live image';
        expect(
          r.artworkProgress?.gaps,
          found ? 0 : (match == 'missing jpeg' ? 2 : 1),
        );
        final offline = CoverStore(() async => dir.path);
        await offline.start();
        final folder = CoverStore.slot('Playlists', list['items'][0] as Json);
        final slot = CoverStore.playlistTrackSlot(folder, target);
        expect(
          offline.lookup(player, '', slot: slot),
          found ? variant(match == 'exact' ? 17 : 88) : null,
        );
        expect(offline.lookup(other, '', slot: slot), isNull);
        _readOnly(b);
      },
    );
  }

  for (final continuation in ['resume', 'skip', 'restart', 'cold']) {
    test('Verified song hints on playlist $continuation', () async {
      final directory = await Directory.systemTemp.createTemp('song-hints-');
      addTearDown(() => directory.delete(recursive: true));
      var b = _Bridge(directory.path);
      var r = await _start(b);
      var serial = 0;
      var songs = 0;
      var stop = true;
      void reply(Json q) {
        final rev = 'list${serial++}';
        if (q['section'] case final String section) {
          if (section == 'Songs') songs++;
          r.accept(
            apple(
              frame: _frame(section, rev, [
                if (section == 'Playlists') ...[0, 1],
                if (section == 'Songs' && songs == 1) ...[17, 18],
              ]),
            ),
          );
          return;
        }
        final folder = int.parse((q['parent'] as String).split(':').last);
        if (stop) {
          expect(folder, 0);
          stop = false;
          r.stopArtworkSync();
        }
        final detail = _frame(
          '',
          rev,
          folder == 0 ? [50] : [17, 19],
          from: q['parent'] as String,
          playlist: 'Track $folder',
          gaps: {17},
        )..addAll(_image(300 + folder));
        r.accept(apple(frame: detail));
      }

      b.reply = reply;
      expect(await r.syncArtwork(r.artworkGesture), isFalse);
      expect(r.pausedArtworkPlaylist, 1);
      await r.covers.settled;
      if (continuation == 'cold') {
        b = _Bridge(directory.path);
        r = await _start(b);
        await r.covers.start();
        b.reply = reply;
      }
      expect(
        await r.syncArtwork(
          r.artworkGesture,
          restart: continuation == 'restart',
          skipPlaylist: continuation == 'skip' ? 1 : null,
        ),
        isTrue,
      );
      expect(songs, continuation == 'restart' ? 2 : 1);
      expect(
        r.artworkProgress?.gaps,
        continuation == 'resume' || continuation == 'skip' ? 0 : 1,
      );
      expect(r.artworkProgress?.skipped, continuation == 'skip' ? 1 : 0);
      _readOnly(b);
    });
  }

  for (final action in [
    'confirmed',
    'changed order',
    'cancelled',
    'wrong ordinal',
  ]) {
    test(
      'A single skipped playlist requires a fresh ordered list ($action)',
      () async {
        final dir = await Directory.systemTemp.createTemp('artwork-skip-');
        addTearDown(() => dir.delete(recursive: true));
        final b = _Bridge(dir.path);
        final r = await _start(b);
        var rev = 0;
        Json overview() => _frame('Playlists', 'p${rev++}', [0, 1, 2]);
        b.reply = (q) {
          if (q['section'] == 'Playlists') {
            r.accept(apple(frame: overview()));
          } else if (q['section'] == 'Songs') {
            r.accept(apple(frame: _frame('Songs', 'songs', [90])));
          } else if (q['page'] != null) {
            r.stopArtworkSync();
            // Stop cancels further reads, not a reply already on the wire.
            r.accept(
              apple(
                frame: _frame(
                  '',
                  'late',
                  [9, 10],
                  page: 1,
                  from: q['parent'] as String,
                  playlist: 'Track 1',
                ),
              ),
            );
          } else {
            final i = int.parse((q['parent'] as String).split(':').last);
            r.accept(
              apple(
                frame: _frame(
                  '',
                  'd$i',
                  [8, 9],
                  from: q['parent'] as String,
                  playlist: 'Track $i',
                  more: i == 1,
                  gaps: i == 1 ? {9} : {},
                )..addAll(_image(900 + i)),
              ),
            );
          }
        };
        expect(await r.syncArtwork(r.artworkGesture), isFalse);
        await r.covers.settled;
        expect(r.pausedArtworkPlaylist, 2);
        expect(r.artworkBookmark?.checked, 6);
        expect(r.artworkBookmark?.pendingRows, 2);
        expect(r.artworkBookmark?.pendingMissing, 1);
        final second = _Bridge(dir.path);
        final next = await _start(second);
        await next.covers.start();
        expect(next.pausedArtworkPlaylist, 2);
        expect(second.requests, isEmpty);
        final visits = <int>[];
        second.reply = (q) {
          if (q['section'] == 'Playlists') {
            final frame = overview();
            if (action == 'changed order') {
              frame['items'][1]['rowKey'] = 'd' * 32;
            }
            if (action == 'cancelled') next.stopArtworkSync();
            next.accept(apple(frame: frame));
          } else if (q['section'] case final String section) {
            next.accept(apple(frame: _frame(section, 's${rev++}', [])));
          } else {
            final i = int.parse((q['parent'] as String).split(':').last);
            visits.add(i);
            next.accept(
              apple(
                frame: _frame(
                  '',
                  'fresh${rev++}',
                  [12, 13],
                  from: q['parent'] as String,
                  playlist: 'Track $i',
                )..addAll(_image(900 + i)),
              ),
            );
          }
        };
        expect(
          await next.syncArtwork(
            next.artworkGesture,
            skipPlaylist: action == 'wrong ordinal' ? 1 : 2,
          ),
          action == 'confirmed',
        );
        if (action == 'confirmed') {
          expect(visits, [2]);
          expect(next.artworkProgress?.skipped, 1);
          expect(next.artworkProgress?.total, 8);
          expect(next.artworkProgress?.gaps, 0);
          expect(next.covers.lookup(player, digest(variant(8))), variant(8));
        } else {
          expect(visits, isEmpty);
          expect(second.requests.length, action == 'wrong ordinal' ? 0 : 1);
          expect(
            next.pausedArtworkPlaylist,
            action == 'changed order' ? null : 2,
          );
          expect(next.artworkBookmark?.index, 1);
          expect(next.artworkProgress?.skipped, 0);
        }
        await next.covers.settled;
        _readOnly(second);
      },
    );
  }

  group('Returning to playlist tracks without positions', () {
    for (final scenario in [
      'exact suffix',
      'changed collection',
      'wrong playlist',
      'different edition',
      'reordered',
      'crossed epoch',
      'position',
      'stale button',
      'repeated row',
      'song disabled',
      'not terminal',
    ]) {
      test(
        'A short last artwork window requires an exact suffix ($scenario)',
        () async {
          final expected = scenario == 'exact suffix';
          final dir = expected
              ? await Directory.systemTemp.createTemp('last-artwork-')
              : null;
          if (dir != null) addTearDown(() => dir.delete(recursive: true));
          var b = _Bridge(dir?.path);
          var r = await _start(b);
          var reads = 0;
          var serial = 0;
          var restarted = false;
          void reply(Json q) {
            if (q['section'] case final String section) {
              r.accept(
                apple(
                  frame: _frame(section, 's${serial++}', [
                    if (section == 'Playlists') 0,
                  ]),
                ),
              );
              return;
            }
            // The final 9-row frame adds no position. Its eight JPEGs were
            // already seen on another row. Never count the suffix twice.
            final page = reads++;
            final data = _frame(
              '',
              'detail$page',
              [
                if (page == 0) ...[
                  1,
                  2,
                  3,
                  4,
                  5,
                ] else
                  for (var n = page == 1 ? 5 : 11; n <= 19; n++) n,
              ],
              from: q['parent'] as String,
              page: page,
              more: page < 2 || scenario == 'not terminal',
              playlist: 'Track 0',
              gaps: page == 1
                  ? {12, 13, 14, 15, 16, 17, 18, 19}
                  : {if (page == 2) 11},
            );
            final rows = data['items'] as List<Json>;
            if (page == 0) {
              data.addAll(_image(100));
              if (scenario == 'repeated row') {
                rows[0]['title'] = 'Track 12';
                rows[0]['rowKey'] = 12.toRadixString(16).padLeft(32, '0');
              }
            } else {
              for (final row in rows) {
                row.remove('position');
              }
            }
            if (page == 2) {
              if (restarted) {
                // No new bytes or hashes for those eight rows yet.
                for (var i = 12; i <= 19; i++) {
                  expect(r.thumbnail(r.libraryRows[i - 1]), variant(i));
                }
              }
              switch (scenario) {
                case 'changed collection':
                  data['collectionId'] = 'different';
                case 'wrong playlist':
                  data['title'] = 'Track 1';
                case 'different edition':
                  rows.last['rowKey'] = 'e' * 32;
                case 'reordered':
                  final a = rows[2];
                  rows[2] = rows[3];
                  rows[3] = a;
                case 'crossed epoch':
                  data['scopeEpoch'] = 'stale';
                case 'position':
                  rows[4]['position'] = 15;
                case 'stale button':
                  rows[1]['id'] = 'ui:detail1:5';
                case 'song disabled':
                  rows[4]['playable'] = false;
              }
            }
            r.accept(apple(frame: data));
          }

          b.reply = reply;
          expect(await r.syncArtwork(r.artworkGesture), expected);
          expect(r.artworkProgress?.total, 20);
          expect(r.artworkProgress?.gaps, expected ? 0 : 8);
          expect(reads, 3);
          _readOnly(b);
          if (dir != null) {
            await r.covers.settled;
            restarted = true;
            reads = 0;
            b = _Bridge(dir.path);
            r = await _start(b);
            b.reply = reply;
            expect(await r.syncArtwork(r.artworkGesture), isTrue);
            expect(r.artworkProgress?.gaps, 0);
            expect(reads, 3);
            _readOnly(b);
          }
        },
      );
    }

    test(
      'A repeated credit leaves only ambiguous slots missing on the way back',
      () async {
        final b = _Bridge();
        final r = await _start(b);
        var serial = 0, reads = 0;
        b.reply = (q) {
          if (q['section'] case final String section) {
            r.accept(
              apple(
                frame: _frame(section, 's${serial++}', [
                  if (section == 'Playlists') 0,
                ]),
              ),
            );
            return;
          }
          final step = reads++;
          final page = [0, 1, 2, 1][step];
          final f = _frame(
            '',
            'detail$step',
            switch (step) {
              0 => [1, 2, 3, 4, 5],
              1 => [5, 6, 7, 8, 9],
              2 => [9, 10, 11, 12, 13],
              _ => [5, 6, 7, 8, 9],
            },
            page: page,
            from: q['parent'] as String,
            playlist: 'Track 0',
            more: page != 2,
            gaps: step == 1 ? {6, 7} : {},
          );
          final rows = f['items'] as List<Json>;
          if (page == 0) {
            f.addAll(_image(200));
          } else {
            for (final row in rows) {
              row.remove('position');
            }
          }
          if (page == 2) {
            rows.last['title'] = 'Track 6';
            rows.last['rowKey'] = '6'.padLeft(32, '0');
          }
          r.accept(apple(frame: f));
        };
        expect(await r.syncArtwork(r.artworkGesture), isTrue);
        expect(r.artworkProgress?.gaps, 1);
        expect(reads, 4);
        _readOnly(b);
      },
    );

    test(
      'a long playlist can fill a clipped row past the small repair limit',
      () async {
        // At the end of this list every row after the opening view is
        // unnumbered. Only the last step back reveals the missing picture.
        final dir = await Directory.systemTemp.createTemp('long-playlist');
        addTearDown(() => dir.delete(recursive: true));
        Future<void> check({required bool cold}) async {
          final b = _Bridge(dir.path);
          final r = await _start(b);
          int reads = 0;
          int rev = 0;
          int? atEnd;
          b.reply = (request) {
            final section = request['section'];
            if (section != null) {
              r.accept(
                apple(
                  frame: _frame(section, 'list${rev++}', [
                    if (section == 'Playlists') 0,
                  ]),
                ),
              );
              return;
            }
            final read = reads++;
            final reverse = read == 20;
            final page = reverse ? 18 : read;
            final positions = List.generate(21, (i) => 1 + page * 20 + i);
            if (reverse) atEnd = r.artworkProgress?.gaps;
            final data = _frame(
              '',
              'detail$read',
              positions,
              from: request['parent'] as String,
              page: page,
              more: page != 19,
              gaps: {if (!reverse) 367},
              playlist: 'Track 0',
            );
            if (page == 0) {
              data.addAll(_image(828));
            } else {
              for (final row in data['items'] as List<Json>) {
                row.remove('position');
              }
            }
            r.accept(apple(frame: data));
          };
          expect(await r.syncArtwork(r.artworkGesture), isTrue);
          expect(r.artworkProgress?.total, 402);
          expect(r.artworkProgress?.gaps, 0);
          expect(r.artworkTemporary, isFalse);
          expect(atEnd, cold ? isNull : 1);
          expect(reads, cold ? 20 : 21);
          _readOnly(b);
        }

        await check(cold: false);
        await check(cold: true);
      },
    );

    // These visibility masks and viewport boundaries were measured on the
    // player. The row labels, identities and JPEGs are all synthetic.
    const forward = [
      (1, 'xx---'),
      (5, '--xxxxxxxxx---'),
      (18, '--xxxxxxxxx----'),
      (32, '-xxxxxxxxxx---'),
      (45, '-xxxxxxxxxx---'),
      (58, '--xxxxxxxxx----'),
      (72, '-xxxxxxxxx----'),
      (85, '-xxxxxxxxxx---'),
      (98, '--xxxxxxxxx---'),
      (108, '-xxxxxxxx'),
    ];
    const back = [
      (95, '-xxxxxxxxx----'),
      (81, '--xxxxxxxxx----'),
      (68, '-xxxxxxxxxx---'),
      (55, '-xxxxxxxxxx---'),
      (41, '--xxxxxxxxx----'),
      (28, '--xxxxxxxxx---'),
      (15, '-xxxxxxxxxx---'),
      (2, '-xxxxxxxxxx---'),
      (1, 'x---'),
    ];
    Json tracks(int i, Object? parent) {
      final (number, mask) = [...forward, ...back][i];
      final positions = List.generate(mask.length, (k) => number + k);
      final data = _frame(
        '',
        'detail$i',
        positions,
        page: i < forward.length ? i : forward.length * 2 - i - 2,
        more: i != forward.length - 1,
        from: parent as String,
        gaps: positions.where((p) => mask[p - number] == '-').toSet(),
        playlist: 'Track 0',
      );
      if (i == 0) {
        data.addAll(_image(212));
      } else {
        for (final row in data['items'] as List<Json>) {
          row.remove('position');
        }
      }
      return data;
    }

    void respond(_Bridge b, Remote r, void Function(int, Json) inspect) {
      int reads = 0;
      var revision = 0;
      b.reply = (request) {
        final section = request['section'];
        if (section != null) {
          final page = _frame(section, 'list${revision++}', [
            if (section == 'Playlists') 0,
          ]);
          r.accept(apple(frame: page));
        } else {
          final page = tracks(reads, request['parent']);
          inspect(reads++, page);
          r.accept(apple(frame: page));
        }
      };
    }

    test('85 first-pass images become 114 and survive a restart', () async {
      final dir = await Directory.systemTemp.createTemp('playlist-sync');
      addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir.path);
      final r = await _start(b);
      int? first;
      respond(b, r, (i, page) {
        if (i == forward.length) first = r.artworkProgress?.gaps;
      });
      expect(await r.syncArtwork(r.artworkGesture), isTrue);
      expect(first, 31);
      expect(r.artworkProgress?.total, 117); // One folder and 116 tracks.
      expect(r.artworkProgress?.gaps, 2);
      expect(r.artworkTemporary, isFalse);
      _readOnly(b);

      final second = _Bridge(dir.path);
      final cold = await _start(second);
      final beforeReturn = <int>[];
      respond(second, cold, (i, page) {
        if (i != forward.length) return;
        for (final row in cold.libraryRows) {
          final n = int.parse(textValue(row['title']).split(' ').last);
          final bytes = cold.thumbnail(row);
          if (bytes == null) {
            beforeReturn.add(n);
          } else {
            expect(bytes, variant(n));
          }
        }
      });
      expect(await cold.syncArtwork(cold.artworkGesture), isTrue);
      expect(beforeReturn, [29, 82]);
      expect(cold.artworkProgress?.gaps, 2);
      _readOnly(second);
    });

    for (final change in [
      'different artist',
      'different collection',
      'reused control',
      'shifted row',
      'partial positions',
      'stop',
    ]) {
      test('Do not link a returning picture after $change', () async {
        final b = _Bridge();
        final r = await _start(b);
        var count = 0;
        respond(b, r, (i, page) {
          count++;
          if (i < forward.length) return;
          final rows = page['items'] as List<Json>;
          switch (change) {
            case 'different artist':
              rows.last['subtitle'] = 'Different';
            case 'different collection':
              page['collectionId'] = 'other';
            case 'reused control':
              page['backId'] = 'ui:detail9:back';
            case 'shifted row':
              rows.first['rowKey'] = '0' * 32;
            case 'partial positions':
              rows.first['position'] = 95;
            case 'stop':
              r.stopArtworkSync();
          }
        });
        expect(await r.syncArtwork(r.artworkGesture), isFalse);
        expect(count, forward.length + 1);
        expect(r.artworkProgress?.gaps, 31);
        _readOnly(b);
      });
    }
  });

  for (final change in [
    'clipped rows',
    'different artist',
    'new outer row',
    'missing number',
    'reused control',
    'other collection',
    'wrong reply',
    'old source',
  ]) {
    test('Returning Songs page with $change', () async {
      final b = _Bridge();
      final r = await _start(b);
      final window = _frame(
        'Songs',
        'back',
        [5, 6, 7, 8, 9],
        page: 1,
        more: true,
        from: 'ui:end:previous',
      );
      final rows = window['items'] as List<Json>;
      switch (change) {
        case 'different artist':
          rows[1]['subtitle'] = 'Changed';
        case 'new outer row':
          rows.removeRange(0, 2);
        case 'missing number':
          rows[2].remove('position');
        case 'reused control':
          rows[2]['id'] = 'ui:start:1';
        case 'other collection':
          window['collectionId'] = 'changed';
        case 'wrong reply':
          window['requestedParent'] = 'ui:another:previous';
        case 'old source':
          window['scopeEpoch'] = 'old';
      }
      final pages = [
        _frame('Playlists', 'empty', []),
        _frame('Songs', 'start', [1, 2, 3, 4], more: true, gaps: {1}),
        _frame(
          'Songs',
          'middle',
          [5, 6, 8, 9],
          page: 1,
          more: true,
          from: 'ui:start:scroll',
          gaps: {6, 8},
        ),
        _frame('Songs', 'end', [10, 11, 12], page: 2, from: 'ui:middle:scroll'),
        window,
        _frame(
          'Songs',
          'top',
          [1, 2, 3, 4],
          more: true,
          from: 'ui:back:previous',
        ),
        _frame('Albums', 'album', []),
        _frame('Artists', 'artists', []),
      ];
      b.reply = (q) => r.accept(apple(frame: pages.removeAt(0)));
      final ok = change == 'clipped rows';
      expect(await r.syncArtwork(r.artworkGesture), ok);
      if (ok) {
        expect(r.artworkProgress?.total, 12);
        expect(r.artworkProgress?.gaps, 0);
        expect(pages, isEmpty);
        expect(b.requests[5]['parent'], 'ui:back:previous');
      } else {
        expect(r.artworkPaused, isTrue);
        expect(b.requests, hasLength(5));
      }
      for (final i in [6, 7, 8]) {
        final slot = CoverStore.slot('Songs', {
          'position': i,
          'rowKey': i.toRadixString(16).padLeft(32, '0'),
        });
        expect(
          r.covers.lookup(player, '', slot: slot),
          ok ? equals(variant(i)) : isNull,
        );
      }
      _readOnly(b);
    });
  }

  test(
    'Stop during a return scroll only accepts the pending page and resumes from there',
    () async {
      final b = _Bridge();
      final r = await _start(b);
      final pages = [
        _frame('Playlists', 'empty', []),
        _frame('Songs', 'start', [1, 2, 3], more: true, gaps: {1}),
        _frame(
          'Songs',
          'middle',
          [4, 6, 7],
          page: 1,
          more: true,
          from: 'ui:start:scroll',
          gaps: {4},
        ),
        _frame('Songs', 'end', [8, 9], page: 2, from: 'ui:middle:scroll'),
      ];
      final returning = Completer<void>();
      b.reply = (q) {
        if (pages.isEmpty) {
          returning.complete();
          return;
        }
        r.accept(apple(frame: pages.removeAt(0)));
      };
      final job = r.syncArtwork(r.artworkGesture);
      await returning.future;
      expect(b.requests.last['parent'], 'ui:end:previous');
      r.stopArtworkSync();
      r.accept(
        apple(
          frame: _frame(
            'Songs',
            'back',
            [4, 5, 6, 7],
            page: 1,
            more: true,
            from: 'ui:end:previous',
          ),
        ),
      );
      expect(await job, isFalse);
      expect(b.requests, hasLength(5));
      expect(r.artworkPaused, isTrue);
      expect(r.libraryRows, hasLength(4));
      pages.addAll([
        _frame('Songs', 'top', [1, 2, 3], more: true, from: 'ui:back:previous'),
        _frame('Albums', 'album', []),
        _frame('Artists', 'artists', []),
      ]);
      expect(await r.syncArtwork(r.artworkGesture), isTrue);
      expect(b.requests[5]['parent'], 'ui:back:previous');
      expect(r.artworkProgress?.total, 9);
      expect(r.artworkProgress?.gaps, 0);
      _readOnly(b);
    },
  );

  for (final check in [
    'first missing',
    'second missing',
    'both missing',
    'anchor moved',
    'anchor changed',
    'anchor unpictured',
    'same key',
    'different row',
    'missing boundary',
    'unverified neighbour',
    'partial result',
    'extra result',
    'different artist',
    'missing bytes',
    'different artist same title',
  ]) {
    test('downloaded song repair handles $check', () async {
      final b = _Bridge();
      final r = await _start(b);
      final first = check == 'first missing';
      final different = check == 'different artist same title';
      final both = check == 'both missing' || different;
      final repairable = first || check == 'second missing' || different;
      final target = _frame(
        'Songs',
        'target',
        [50, 51, 52, if (check != 'missing boundary') 53],
        gaps: {if (first || both) 51, if (!first) 52},
        search: true,
      );
      final all = target['items'] as List;
      for (final item in [all[1], all[2]]) {
        item['title'] = 'Same title';
        item['rowKey'] = 'a' * 32;
      }
      if (different) all[2]['subtitle'] = 'Other artist';
      if (check == 'unverified neighbour') all.first['subtitle'] = '';
      final result = _frame(
        'Songs',
        'result',
        [1, 2, if (check == 'extra result') 3],
        from: 'ui:search-songs',
        query: 'Same title',
        more: check == 'partial result',
      );
      for (int i = 0; i < 2; i++) {
        final item = result['items'][i];
        for (final field in ['title', 'rowKey', 'subtitle']) {
          item[field] = all[i + 1][field];
        }
        item.addAll(_image(check == 'anchor moved' ? 52 - i : 51 + i));
      }
      final anchor = result['items'][0];
      final missing = result['items'][1];
      if (check == 'anchor changed') anchor.addAll(_image(91));
      if (check == 'anchor unpictured') {
        anchor.remove('thumb');
        anchor.remove('thumbKey');
      }
      if (check == 'same key') missing.addAll(_image(51));
      if (check == 'different row') missing['rowKey'] = 'f' * 32;
      if (check == 'different artist') missing['subtitle'] = 'Other';
      if (check == 'missing bytes') missing.remove('thumb');
      b.reply = (args) {
        final section = args['section'];
        final frame = section == 'Songs'
            ? target
            : section != null
            ? _frame(section as String, section, [])
            : args['songQuery'] == ''
            ? _frame(
                'Songs',
                'clear',
                [50],
                search: true,
                from: 'ui:search-songs',
              )
            : result;
        r.accept(apple(frame: frame));
      };
      expect(await r.syncArtwork(r.artworkGesture), isTrue);
      for (final i in [1, 2]) {
        final slot = CoverStore.slot('Songs', all[i] as Json);
        expect(
          r.covers.lookup(player, '', slot: slot),
          repairable || (!both && i == 1) ? variant(50 + i) : isNull,
        );
        expect(r.covers.lookup(other, '', slot: slot), isNull);
      }
      expect(r.artworkProgress?.gaps, repairable ? 0 : (both ? 2 : 1));
      final searches = b.requests.where((q) => q['songQuery'] == 'Same title');
      expect(
        searches,
        hasLength(
          const {
                'both missing',
                'missing boundary',
                'unverified neighbour',
              }.contains(check)
              ? 0
              : 1,
        ),
      );
      _readOnly(b);
    });
  }

  for (final refusal in [
    'duplicate',
    'duplicate artist',
    'wrong artist',
    'uncredited',
    'truncated',
    'partial',
    'wrong key',
    'missing bytes',
  ]) {
    test('Keep an empty slot for $refusal', () async {
      final b = _Bridge();
      final r = await _start(b);
      final target = _frame('Songs', 'target', [51], gaps: {51}, search: true);
      final row = target['items'][0] as Json;
      if (refusal == 'uncredited') row['subtitle'] = '';
      if (refusal == 'truncated') row['title'] = 'x' * 97;
      if (refusal.startsWith('duplicate')) {
        target['items'].add(<String, dynamic>{
          ...row,
          'position': 52,
          'id': 'ui:target:52',
          if (refusal == 'duplicate artist') 'rowKey': 'e' * 32,
        });
      }
      final result = _frame(
        'Songs',
        'result',
        [51],
        from: 'ui:search-songs',
        query: 'Track 51',
        more: refusal == 'partial',
      );
      if (refusal == 'wrong artist') {
        result['items'][0]['subtitle'] = 'new artist';
      }
      if (refusal == 'wrong key') result['items'][0]['rowKey'] = 'b' * 32;
      if (refusal == 'missing bytes') result['items'][0].remove('thumb');
      b.reply = (args) {
        final section = args['section'];
        final frame = section == 'Songs'
            ? target
            : section != null
            ? _frame(section as String, section, [])
            : args['songQuery'] == ''
            ? _frame(
                'Songs',
                'clear',
                [51],
                gaps: {51},
                search: true,
                from: 'ui:search-songs',
              )
            : result;
        r.accept(apple(frame: frame));
      };
      expect(await r.syncArtwork(r.artworkGesture), isTrue);
      expect(
        r.covers.lookup(player, '', slot: CoverStore.slot('Songs', row)),
        isNull,
      );
      expect(r.artworkProgress?.gaps, refusal.startsWith('duplicate') ? 2 : 1);
      _readOnly(b);
      if (refusal.startsWith('duplicate') ||
          refusal == 'uncredited' ||
          refusal == 'truncated') {
        expect(b.requests.any((q) => q.containsKey('songQuery')), isFalse);
      }
    });
  }

  for (final reason in [
    'Stop',
    'background',
    'tab',
    'disconnected',
    'epoch',
    'player',
    'no wake',
    'no covers',
    'mutation',
    'stale',
    'wrong section',
  ]) {
    test('No follow-up or automatic retry after $reason', () async {
      final b = _Bridge();
      final r = await _start(b);
      final job = r.syncArtwork(r.artworkGesture);
      await _tick();
      expect(r.syncingArtwork, isTrue);
      expect(b.requests.single['section'], 'Playlists');
      final list = _frame('Playlists', 'reply', [1, 2, 3], more: true);
      switch (reason) {
        case 'Stop':
          r.stopArtworkSync();
        case 'background':
          r.setForeground(false);
          r.setForeground(true);
        case 'tab':
          await r.enterTab(0);
          r.restoreTab(1);
        case 'disconnected':
          r.accept(apple(authorized: false));
        case 'epoch':
          r.accept(apple(frame: list)..['state']['sourceEpoch'] = 'changed');
        case 'player':
          r.accept(apple(frame: list, scope: other));
        case 'no wake':
          r.accept(apple(frame: list, wake: false));
        case 'no covers':
          r.accept(apple(frame: list, covers: false));
        case 'mutation':
          r.accept(apple(frame: list)..['mutationPending'] = true);
        case 'stale':
          r.accept(apple(frame: list..['invalidated'] = true));
        case 'wrong section':
          r.accept(apple(frame: _frame('Songs', 'wrong', [1, 2])));
      }
      expect(await job, isFalse);
      r.accept(apple(frame: list));
      await _tick();
      expect(r.syncingArtwork, isFalse);
      expect(r.artworkPaused, isTrue);
      expect(r.canExtendLibrary, isFalse);
      expect(b.requests, hasLength(1));
      _readOnly(b);
    });
  }

  test('Stop at dispatch retires confirmation and sends no browse', () async {
    final b = _Bridge();
    final r = await _start(b);
    final gesture = r.artworkGesture;
    void stop() {
      if (r.syncingArtwork && r.libraryLoading) r.stopArtworkSync();
    }

    r.addListener(stop);
    expect(await r.syncArtwork(gesture), isFalse);
    expect(b.calls, isEmpty);
    expect(await r.syncArtwork(gesture), isFalse);
    expect(b.calls, isEmpty);
  });

  for (final reply in [
    'slow',
    'arriving',
    'timeout',
    'native timeout',
    'changed',
    'stop',
  ]) {
    testWidgets('Only confirmed sync waits for a slow picture page: $reply', (
      t,
    ) async {
      final b = _Bridge();
      final r = await _start(b);
      final job = r.syncArtwork(r.artworkGesture);
      await t.pump();
      r.accept(apple(frame: _frame('Playlists', 'empty', [])));
      await t.pump();
      r.accept(apple(frame: _frame('Songs', 'a', [1, 2], more: true)));
      await t.pump();
      expect(b.requests.last['parent'], 'ui:a:scroll');
      r.accept(apple(frame: {'loading': true}));
      await t.pump(const Duration(seconds: 18));
      expect(r.syncingArtwork, isTrue);
      expect(b.requests, hasLength(3));
      if (reply == 'arriving' || reply == 'timeout') {
        await t.pump(const Duration(seconds: 26));
        expect(r.syncingArtwork, isTrue);
        expect(b.requests, hasLength(3));
        if (reply == 'timeout') await t.pump(const Duration(seconds: 3));
      } else if (reply == 'native timeout') {
        r.accept(
          apple(frame: {})
            ..['status'] =
                'No reply. Checking the player without repeating the action…',
        );
      } else if (reply == 'stop') {
        r.stopArtworkSync();
      }
      final next = _frame(
        'Songs',
        'b',
        [3, 4],
        page: 1,
        from: reply == 'changed' ? 'ui:stale:scroll' : 'ui:a:scroll',
      );
      r.accept(apple(frame: next));
      await t.pump();
      if (reply == 'slow' || reply == 'arriving') {
        expect(r.artworkProgress?.total, 4);
        expect(b.requests.last['section'], 'Albums');
        expect(b.requests, hasLength(4));
        r.stopArtworkSync();
      } else {
        expect(b.requests, hasLength(3));
        expect(r.artworkPaused, isTrue);
        expect(r.artworkProgress?.total, 2);
        if (reply.contains('timeout')) {
          expect(r.artworkPauseReason, contains('took too long'));
        }
        if (reply == 'changed') {
          expect(r.artworkPauseReason, contains('verify'));
        }
      }
      expect(await job, isFalse);
      _readOnly(b);
    });
  }

  test(
    'Stop, late page and explicit Resume continue only that numbered list',
    () async {
      final b = _Bridge();
      final r = await _start(b);
      final job = r.syncArtwork(r.artworkGesture);
      await _tick();
      r.accept(apple(frame: _frame('Playlists', 'empty', [])));
      await _tick();
      r.accept(apple(frame: _frame('Songs', 'a', [1, 2, 3], more: true)));
      await _tick();
      expect(b.requests.last['parent'], 'ui:a:scroll');
      r.stopArtworkSync();
      expect(r.canSyncArtwork, isFalse);
      r.accept(
        apple(
          frame: _frame(
            'Songs',
            'b',
            [4, 5, 6],
            more: true,
            page: 1,
            from: 'ui:a:scroll',
          ),
        ),
      );
      expect(await job, isFalse);
      await _tick();
      expect(b.requests, hasLength(3));
      expect(r.artworkProgress?.total, 3);
      expect(r.artworkPaused, isTrue);
      expect(r.canSyncArtwork, isTrue);
      final resume = r.syncArtwork(r.artworkGesture);
      await _tick();
      expect(b.requests, hasLength(4));
      expect(b.requests.last['parent'], 'ui:b:scroll');
      expect(r.artworkProgress?.total, 6);
      expect(b.requests.last['page'], 2);
      r.stopArtworkSync();
      r.accept(
        apple(frame: _frame('Songs', 'c', [7], from: 'ui:b:scroll', page: 2)),
      );
      expect(await resume, isFalse);
      _readOnly(b);
    },
  );

  test(
    'Stop warns about a failed receipt and Resume retries without losing pictures',
    () async {
      final dir = await Directory.systemTemp.createTemp('cover-receipt');
      addTearDown(() => dir.delete(recursive: true));
      final blocked = Directory.fromUri(
        dir.uri.resolve('artwork-progress-v1.json.tmp'),
      );
      await blocked.create();
      final b = _Bridge(dir.path);
      final r = await _start(b);
      final saves = <bool>[];
      r.addListener(() {
        if (r.syncingArtwork) saves.add(r.artworkProgressTemporary);
      });
      b.reply = (q) {
        if (q['section'] == 'Playlists') {
          r.accept(apple(frame: _frame('Playlists', 'first', [])));
        } else {
          r.stopArtworkSync();
        }
      };
      expect(await r.syncArtwork(r.artworkGesture), isFalse);
      await r.covers.settled;
      expect(saves, contains(true));
      expect(r.artworkPaused, isTrue);
      expect(r.artworkProgressTemporary, isTrue);
      expect(r.artworkTemporary, isFalse);
      expect(r.artworkBookmark?.stage, ArtworkStage.songs);
      final restarted = await _start(_Bridge(dir.path));
      await restarted.covers.start();
      expect(restarted.artworkBookmark, isNull);
      await blocked.delete();
      b.reply = (q) => r.stopArtworkSync();
      expect(await r.syncArtwork(r.artworkGesture), isFalse);
      await r.covers.settled;
      expect(r.artworkPaused, isTrue);
      expect(r.artworkProgressTemporary, isFalse);
      final saved = await _start(_Bridge(dir.path));
      await saved.covers.start();
      expect(saved.artworkBookmark?.stage, ArtworkStage.songs);
      expect(saved.artworkProgressTemporary, isFalse);
      _readOnly(b);
    },
  );

  test(
    'Restart restores progress for one player only, never a query or control',
    () async {
      final dir = await Directory.systemTemp.createTemp('cover-marker');
      addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir.path);
      final r = await _start(b);
      final started = Completer<void>();
      b.reply = (q) {
        if (q['section'] == 'Playlists') {
          r.accept(apple(frame: _frame('Playlists', 'private', [])));
        } else {
          r.stopArtworkSync();
          started.complete();
        }
      };
      final job = r.syncArtwork(r.artworkGesture);
      await started.future;
      expect(await job, isFalse);
      await r.covers.settled;
      final file = File.fromUri(dir.uri.resolve('artwork-progress-v1.json'));
      final body = await file.readAsString();
      for (final excluded in [
        'ui:',
        'private',
        'Songs',
        'Track',
        'Artist',
        player,
      ]) {
        expect(body, isNot(contains(excluded)));
      }
      final b2 = _Bridge(dir.path);
      final r2 = await _start(b2);
      await r2.covers.start();
      expect(b2.calls, isEmpty);
      expect(r2.artworkBookmark?.stage, ArtworkStage.songs);
      expect(r2.covers.artworkBookmark(other), isNull);
      final saved = r2.artworkBookmark;
      final interrupted = r2.syncArtwork(r2.artworkGesture);
      r2.stopArtworkSync();
      expect(await interrupted, isFalse);
      expect(b2.calls, isEmpty);
      expect(r2.artworkBookmark, same(saved));
      expect(await file.readAsString(), body);
      final first = Completer<void>();
      b2.reply = (q) {
        r2.stopArtworkSync();
        first.complete();
      };
      final again = r2.syncArtwork(r2.artworkGesture);
      await first.future;
      expect(await again, isFalse);
      expect(b2.requests.single['section'], 'Songs');
      await r2.covers.settled;
      await file.writeAsString(body.replaceFirst('[2,', '[4,'));
      final bad = CoverStore(() async => dir.path);
      await bad.start();
      expect(bad.artworkBookmark(player), isNull);
      await r2.clearCovers();
      expect(await file.exists(), isFalse);
      expect(r2.artworkProgress, isNull);
      _readOnly(b2);
    },
  );

  test(
    'No sync for unsolicited media, incomplete permission or stale confirmation',
    () async {
      final b = _Bridge();
      final r = await _start(b);
      final tap = r.artworkGesture;
      for (final snapshot in [
        apple(wake: false),
        apple(covers: false),
        apple(browse: false),
        apple(scope: ''),
        apple(authorized: false),
      ]) {
        r.accept(snapshot);
        expect(r.offersArtworkSync, isFalse);
        expect(await r.syncArtwork(r.artworkGesture), isFalse);
      }
      r.accept(apple(frame: _frame('Songs', 'new', [0])));
      expect(await r.syncArtwork(tap), isFalse);
      expect(b.calls, isEmpty);
    },
  );

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      '$platform Skip needs its own confirmation and cannot skip a changed list',
      (t) async {
        t.view.physicalSize = const Size(320, 710);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final b = _Bridge();
        final r = Remote(b);
        await t.pumpWidget(DapRemoteApp(remote: r));
        await t.pumpAndSettle();
        await r.covers.markArtwork(
          player,
          ArtworkBookmark(
            stage: ArtworkStage.tracks,
            order: 'e' * 64,
            index: 2,
            checked: 5445,
            missing: 281,
            pendingRows: 70,
            pendingMissing: 12,
          ),
        );
        r.accept(apple(frame: _frame('Playlists', 'start', [3, 4, 5, 6])));
        await t.pump();
        await t.tap(find.text('Library').last);
        await t.pumpAndSettle();
        b.calls.clear();
        expect(
          find.textContaining('5515 checked · 293 missing'),
          findsOneWidget,
        );
        expect(find.text('Resume').hitTestable(), findsOneWidget);
        Future<void> press(String text) async {
          await t.ensureVisible(find.text(text).last);
          await t.pumpAndSettle();
          await t.tap(find.text(text).hitTestable().last);
          await t.pumpAndSettle();
        }

        await press('Skip playlist 3');
        expect(find.text('Skip playlist 3?'), findsOneWidget);
        expect(find.text('Start over'), findsNothing);
        await press('Cancel');
        expect(b.calls, isEmpty);
        expect(r.artworkProgress?.total, 5515);
        await press('Skip playlist 3');
        b.reply = (args) {
          r.accept(apple(frame: _frame('Playlists', 'changed', [7, 8, 9, 10])));
        };
        await press('Skip and continue');
        expect(b.requests.single['section'], 'Playlists');
        expect(r.artworkPaused, isTrue);
        expect(r.pausedArtworkPlaylist, isNull);
        expect(r.artworkBookmark?.index, 2);
        expect(find.text('Skip playlist 3'), findsNothing);
        expect(r.artworkProgress?.skipped, 0);
        expect(find.textContaining('playlists changed'), findsOneWidget);
        _readOnly(b);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
    for (final size in [const Size(390, 820), const Size(800, 600)]) {
      testWidgets(
        '$platform Search keeps its focus when Sync hides at ${size.width}',
        (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          final b = _Bridge();
          final r = Remote(b);
          await t.pumpWidget(DapRemoteApp(remote: r));
          await t.pumpAndSettle();
          r.accept(apple(frame: _frame('Albums', 'grid', [0, 1, 2, 3])));
          await t.pump();
          await t.tap(find.text('Library').last);
          await t.pumpAndSettle();
          final field = find.byType(EditableText);
          final sync = find.text('Sync all artwork');
          expect(sync.hitTestable(), findsOneWidget);
          if (size.width > size.height) {
            expect(find.text('Track 0').first.hitTestable(), findsOneWidget);
            expect(t.getCenter(sync).dx, greaterThan(t.getCenter(field).dx));
          } else {
            expect(t.getCenter(sync).dy, lessThan(t.getCenter(field).dy));
          }
          final state = t.state<EditableTextState>(field);
          await t.enterText(field, 'Tr');
          await t.pumpAndSettle();
          expect(sync, findsNothing);
          expect(t.state<EditableTextState>(field), same(state));
          expect(t.widget<EditableText>(field).focusNode.hasFocus, isTrue);
          t.testTextInput.enterText('track 1');
          await t.pumpAndSettle();
          expect(find.text('Track 0'), findsNothing);
          expect(find.text('Track 1'), findsOneWidget);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }
    testWidgets(
      '$platform Library confirms, shows counts, stops and resumes on a small screen',
      (t) async {
        t.view.physicalSize = const Size(320, 710);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
        final b = _Bridge();
        final r = Remote(b);
        await t.pumpWidget(DapRemoteApp(remote: r));
        await t.pumpAndSettle();
        r.accept(apple(frame: _frame('Playlists', 'start', [3, 4, 5, 6])));
        await t.pump();
        await t.tap(find.text('Library').last);
        await t.pumpAndSettle();
        expect(find.text('Sync all artwork').hitTestable(), findsOneWidget);
        b.calls.clear();
        Future<void> press(String title) async {
          await t.tap(find.text(title).hitTestable().last);
          await t.pumpAndSettle();
        }

        await press('Sync all artwork');
        expect(find.textContaining('can wake the player'), findsOneWidget);
        await press('Cancel');
        expect(b.calls, isEmpty);
        await press('Sync all artwork');
        await t.tap(find.text('Sync').last);
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        expect(b.requests.single['section'], 'Playlists');
        final stop = find.text('Stop');
        final initialStop = t.getCenter(stop);
        expect(find.text('Stage 1 of 6 · Playlists'), findsOneWidget);
        expect(find.textContaining('Keep the app open.'), findsOneWidget);
        r.accept(
          apple(
            frame: _frame('Playlists', 'test', [0, 1], gaps: {1}, more: true),
          ),
        );
        await t.pump();
        expect(find.text('2 checked · 1 missing'), findsOneWidget);
        expect(find.text('1 row with artwork'), findsOneWidget);
        expect(t.getCenter(stop), initialStop);
        t.view.physicalSize = const Size(710, 320);
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pump();
        expect(stop.hitTestable(), findsOneWidget);
        t.view.physicalSize = const Size(320, 710);
        t.platformDispatcher.clearTextScaleFactorTestValue();
        await t.pump();
        expect(find.text('Stop').hitTestable(), findsOneWidget);
        await t.tap(find.text('Stop'));
        await t.pump();
        r.accept(
          apple(
            frame: _frame(
              'Playlists',
              'end',
              [2, 3],
              page: 1,
              from: 'ui:test:scroll',
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.textContaining('Artwork sync paused'), findsOneWidget);
        expect(
          find.textContaining('Resume before closing the app.'),
          findsOneWidget,
        );
        expect(find.text('Resume').hitTestable(), findsOneWidget);
        await press('Resume');
        expect(find.text('Resume artwork sync?'), findsOneWidget);
        await press('Cancel');
        expect(b.requests, hasLength(2));
        _readOnly(b);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
}
