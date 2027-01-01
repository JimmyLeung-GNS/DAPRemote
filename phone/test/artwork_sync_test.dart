import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dx340_phone/cover_store.dart';
import 'package:dx340_phone/main.dart' show DapRemoteApp;
import 'package:dx340_phone/remote.dart';
import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apple_library_test.dart' show apple;
import 'continuous_library_test.dart' show assisted;
import 'cover_store_test.dart' show digest, variant, player, other;
import 'remote_test.dart' show FakeBridge;

part 'artwork_overlap_cases.dart';
part 'artwork_retry_cases.dart';
part 'artwork_stable_window_cases.dart';
part 'artwork_confirmed_tail_cases.dart';
part 'artwork_numbered_return_cases.dart';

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

Future<void> _visit(Remote r, _Bridge b, {String mode = ''}) async {
  final opening = _frame('Playlists', 'before', [4]);
  if (mode == 'no position') opening['items'][0].remove('position');
  r.accept(apple(frame: opening));
  await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
  final detail = _frame(
    '',
    'open',
    [1, 2, 3],
    playlist: 'Track 4',
    from: 'ui:before:4',
    gaps: {2},
  );
  if (mode == 'album') detail['albumTracks'] = true;
  detail.addAll(_image(500));
  r.accept(apple(frame: detail));
  await r.covers.settled;
  b.requests.clear();
  b.calls.clear();
}

ArtworkBookmark _receipt() => ArtworkBookmark(
  stage: ArtworkStage.tracks,
  index: 30,
  order: 'd' * 64,
  checked: 7901,
  missing: 685,
  pendingRows: 84,
  pendingMissing: 26,
);

Json _playlistResponse(Json q, int step) {
  if (q['section'] == 'Playlists') {
    return _frame('Playlists', 'fresh$step', [3, 4, 5]);
  }
  return _frame(
    '',
    'checked$step',
    [1, 2, 3],
    from: q['parent'] as String,
    playlist: 'Track 4',
  )..addAll(_image(500));
}

void main() {
  _artworkOverlapCases();
  _artworkRetryCases();
  _sameLastViewCases();
  _confirmedTailCases();
  _numberedReturnCases();
  for (final mode in [
    'fresh',
    'paused',
    'stop on request',
    'stop before request',
    'background',
    'changed section',
    'different playlist',
    'stale gesture',
    'changed grant',
    'album',
    'no position',
    'new order',
    'changed scope',
    'stale header',
    'wrong live control',
    'late sibling',
    'many pages',
    'missing picture',
    'pending bookmark',
  ]) {
    test('Check one playlist only, $mode', () async {
      final dir = await Directory.systemTemp.createTemp('one-playlist-');
      addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir.path);
      final r = await _start(b);
      final hasReceipt = mode != 'fresh';
      if (hasReceipt) await r.covers.markArtwork(player, _receipt());
      expect(r.playlistArtworkGesture, isNull);
      await _visit(r, b, mode: mode);
      if (mode == 'album' || mode == 'no position') {
        expect(r.playlistArtworkGesture, isNull);
        expect(r.showsPlaylistArtwork, isFalse);
        expect(b.calls, isEmpty);
        return;
      }
      final tap = r.playlistArtworkGesture!;
      if (mode == 'stale gesture') {
        r.setForeground(false);
        r.setForeground(true);
      } else if (mode == 'changed grant') {
        r.accept(apple(covers: false));
      } else if (mode == 'pending bookmark') {
        await r.covers.markArtwork(
          player,
          ArtworkBookmark(stage: ArtworkStage.songs, checked: 108),
        );
      }
      final mark = r.artworkBookmark;
      var step = 0;
      void onStart() {
        if (r.syncingPlaylistArtwork && mode == 'stop before request') {
          r.stopArtworkSync();
        }
      }

      r.addListener(onStart);
      b.reply = (q) {
        expect(r.syncingPlaylistArtwork, isTrue);
        expect(r.artworkBookmark, same(mark));
        if (mode == 'stop on request') {
          r.stopArtworkSync();
          return;
        }
        if (mode == 'background') {
          r.setForeground(false);
          return;
        }
        final i = step++;
        expect(q['songQuery'], isNull);
        if (i == 0) expect(q['section'], 'Playlists');
        if (i == 1) expect(q['parent'], 'ui:fresh0:4');
        Json frame = _playlistResponse(q, i);
        if (i == 0 && mode == 'changed section') {
          frame = _frame('Albums', 'f$i', [4]);
        }
        if (i == 0 && mode == 'new order') frame['items'][1]['position'] = 9;
        if (i == 0 && mode == 'stale header') {
          frame['items'][1]['id'] = 'ui:before:4';
        }
        if (i == 1 && mode == 'different playlist') {
          frame['title'] = 'Not Track 4';
        }
        if (i == 1 && mode == 'wrong live control') {
          frame['requestedParent'] = 'ui:old:4';
        }
        if (i == 1 && mode == 'changed scope') frame['scopeEpoch'] = 'new';
        if (i == 1 && mode == 'late sibling') frame['albumTracks'] = true;
        if (i == 1 && mode == 'missing picture') {
          frame['items'][1]
            ..remove('thumbKey')
            ..remove('thumb');
        }
        if (i >= 1 && mode == 'many pages') {
          frame = _frame(
            '',
            'step$i',
            [i * 2 - 1, i * 2, i * 2 + 1],
            from: q['parent'] as String,
            playlist: 'Track 4',
            page: i - 1,
            more: i < 8,
          );
          if (i == 1) frame.addAll(_image(500));
        }
        r.accept(apple(frame: frame));
      };
      final result = await r.syncPlaylistArtwork(tap);
      r.removeListener(onStart);
      _readOnly(b);
      final good = const {
        'fresh',
        'paused',
        'missing picture',
        'many pages',
      }.contains(mode);
      if (good) {
        expect(result?.complete, isTrue);
        expect(result?.rows, mode == 'many pages' ? 17 : 3);
        expect(result?.gaps, mode == 'missing picture' ? 1 : 0);
        expect(r.library['title'], 'Track 4');
        expect(
          r.thumbnail(r.libraryRows[1]),
          mode == 'missing picture' ? isNull : variant(2),
        );
        expect(step, mode == 'many pages' ? 9 : 2);
      } else {
        expect(result?.complete, isNot(true));
      }
      if (const {
        'stop before request',
        'changed grant',
        'pending bookmark',
        'stale gesture',
      }.contains(mode)) {
        expect(b.calls, isEmpty);
      }
      if (const {
        'stale header',
        'new order',
        'changed section',
      }.contains(mode)) {
        expect(b.requests, hasLength(1));
      }
      expect(r.syncingArtwork, isFalse);
      expect(r.artworkBookmark, same(mark));
      expect(r.artworkPaused, hasReceipt);
      await r.covers.settled;
      final restarted = await _start(_Bridge(dir.path));
      expect(restarted.artworkBookmark?.index, mark?.index);
      expect(restarted.artworkBookmark?.total, mark?.total);
      expect(restarted.artworkBookmark?.gaps, mark?.gaps);
      expect(restarted.artworkBookmark?.order, mark?.order);
      expect(restarted.artworkBookmark?.stage, mark?.stage);
    });
  }

  for (final mode in [
    'matching positions',
    'unnumbered opening',
    'mixed return',
    'one matching anchor',
    'shifted',
    'hole',
    'changed label',
    'newly adjacent',
    'wrong playlist',
    'stale control',
    'back without positions',
  ]) {
    test('Playlist positions restored near the top, $mode', () async {
      final dir = await Directory.systemTemp.createTemp('playlist-positions-');
      addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir.path);
      final r = await _start(b);
      var serial = 0, reads = 0;
      final unnumbered = mode == 'unnumbered opening';
      final valid = const {
        'matching positions',
        'back without positions',
      }.contains(mode);
      b.reply = (request) {
        if (request['section'] case final String section) {
          r.accept(
            apple(
              frame: _frame(section, 'grid${serial++}', [
                if (section == 'Playlists') 0,
              ]),
            ),
          );
          return;
        }
        final step = reads++;
        final returning = step == 3;
        final page = [0, 1, 2, 1][step];
        final rowNumbers = switch (step) {
          0 => [1, 2, 3, 4, 5],
          1 => [5, 6, 7, 8, 9],
          2 => [9, 10, 11, 12, 13],
          _ => [
            for (
              var i = mode == 'one matching anchor' ? 5 : 1;
              i <= (mode == 'newly adjacent' ? 8 : 10);
              i++
            )
              i,
          ],
        };
        final frame = _frame(
          '',
          'p$step',
          rowNumbers,
          from: request['parent'] as String,
          page: page,
          playlist: 'Track 0',
          more: page != 2,
          gaps: returning ? {} : {3, 7},
        );
        if (page == 0) frame.addAll(_image(98));
        final rows = frame['items'] as List<Json>;
        if (!returning && (page != 0 || unnumbered) ||
            returning && mode == 'back without positions') {
          for (final row in rows) {
            row.remove('position');
          }
        }
        if (returning) {
          switch (mode) {
            case 'mixed return':
              rows.last.remove('position');
            case 'shifted':
              for (final row in rows) {
                row['position'] = (row['position'] as int) + 1;
              }
            case 'hole':
              rows.last['position'] = 11;
            case 'changed label':
              rows[1]['subtitle'] = 'Guest';
            case 'wrong playlist':
              frame['collectionId'] = 'different';
            case 'stale control':
              rows[0]['id'] = 'ui:p0:1';
          }
        }
        r.accept(apple(frame: frame));
      };
      expect(await r.syncArtwork(r.artworkGesture), valid);
      _readOnly(b);
      expect(reads, 4);
      expect(r.artworkProgress?.total, 14);
      expect(r.artworkProgress?.gaps, valid ? 0 : 2);
      await r.covers.settled;
      if (!valid) {
        expect(r.pausedArtworkPlaylist, 1);
        return;
      }
      final check = _Bridge(dir.path);
      final cold = await _start(check);
      var steps = 0;
      final restored = <List<int>?>[];
      check.reply = (request) {
        if (request['section'] case final String section) {
          cold.accept(
            apple(
              frame: _frame(section, 'fresh${serial++}', [
                if (section == 'Playlists') 0,
              ]),
            ),
          );
          return;
        }
        final page = steps++;
        if (page == 2) {
          restored.addAll([
            for (final i in [2, 6]) cold.thumbnail(cold.libraryRows[i]),
          ]);
          cold.stopArtworkSync();
        }
        final response = _frame(
          '',
          'fresh$page',
          [for (int n = page * 4 + 1; n <= page * 4 + 5; n++) n],
          page: page,
          from: request['parent'] as String,
          playlist: 'Track 0',
          more: page < 2,
          gaps: {3, 7},
        );
        if (page == 0) response.addAll(_image(98));
        if (page != 0) {
          for (final row in response['items'] as List<Json>) {
            row.remove('position');
          }
        }
        cold.accept(apple(frame: response));
      };
      await cold.syncArtwork(cold.artworkGesture);
      expect(steps, 3);
      expect(restored, [variant(3), variant(7)]);
      await cold.covers.settled;
      _readOnly(check);
    });
  }
  // The source can scroll its header out of sight without adding a song.
  // Playlist 11 returned the same single numbered row on the second page.
  for (final mode in [
    'one',
    'several',
    'old handle',
    'changed label',
    'missing position',
    'position gap',
    'wrong player epoch',
    'missing previous',
    'other collection',
    'mismatched credit',
    'reused scroll',
    'playlist action',
    'unexpected filter',
    'changed track number',
    'unverified opening',
  ]) {
    test('Numbered playlist end on a header scroll, $mode', () async {
      final b = _Bridge();
      final r = await _start(b);
      var reads = 0, serial = 0;
      final many = mode == 'several' || mode == 'position gap';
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
        expect(step, lessThan(2));
        final data = _frame(
          '',
          'short$step',
          [
            1,
            if (many) ...[2, 3],
          ],
          from: q['parent'] as String,
          page: step,
          more: step == 0,
          playlist: 'Track 0',
          gaps: {if (step == 0) 1},
        );
        final first = data['items'][0] as Json;
        if (mode == 'position gap') data['items'][2]['position'] = 4;
        if (step == 0) {
          data.addAll(_image(76));
          if (mode == 'unverified opening') first.remove('position');
        } else {
          switch (mode) {
            case 'old handle':
              first['id'] = 'ui:short0:1';
            case 'changed label':
              first['title'] = 'Other';
            case 'mismatched credit':
              first['subtitle'] = 'Different';
            case 'changed track number':
              first['trackNumber'] = 3;
            case 'missing position':
              first.remove('position');
            case 'wrong player epoch':
              data['scopeEpoch'] = 'old';
            case 'missing previous':
              data.remove('previousId');
            case 'other collection':
              data['collectionId'] = 'other';
            case 'reused scroll':
              data['backId'] = 'ui:short0:scroll';
            case 'playlist action':
              data['playlistPlayId'] = 'ui:short1:playlist-play';
            case 'unexpected filter':
              data['appleSongQuery'] = 'other';
          }
        }
        r.accept(apple(frame: data));
      };
      final ok = mode == 'one' || mode == 'several';
      expect(await r.syncArtwork(r.artworkGesture), ok);
      expect(reads, 2);
      expect(r.artworkProgress?.total, many ? 4 : 2);
      expect(r.artworkProgress?.gaps, ok ? 0 : 1);
      expect(r.pausedArtworkPlaylist, ok ? null : 1);
      _readOnly(b);
    });
  }

  // Synthetic row keys with repeated credits at the two measured joins of
  // playlist 5. Different rows with the same credit have different JPEGs.
  for (final example in [
    'distinct occurrences',
    'one-row joins',
    'one-row joins without new pictures on restart',
    'one-row joins with no images on return',
    'one-row joins with conflicting images',
    'one-row joins stopped before confirmation',
    'one-row joins after a changed ending',
    'one-row joins after an unnumbered return',
    'one-row joins with a repeated numbered song',
    'one-row joins with an unnumbered duplicate',
    'one-row joins with a different tail',
    'one-row joins with no confirmed opening',
    'one-row joins with an edited return',
    'one-row joins with a clipped boundary',
    'one-row joins with a reused control',
    'changed prefix',
    'new parent',
    'different following song',
    'edited return',
    'ambiguous join',
    'one repeated anchor',
    'no opening positions',
    'incomplete opening',
    'reused control',
    'changed offset',
    'fresh live image',
    'missing left neighbour',
    'missing right neighbour',
  ]) {
    test('Playlist occurrence covers, $example', () async {
      final dir = await Directory.systemTemp.createTemp('proof-art-');
      addTearDown(() => dir.delete(recursive: true));
      final duplicateStart =
          example == 'one-row joins with a repeated numbered song' ||
          example == 'one-row joins with an unnumbered duplicate';
      final lostPositions =
          example == 'one-row joins with an unnumbered duplicate';
      final repeated = {
        25: 17,
        29: 18,
        30: 22,
        31: 19,
        32: 21,
        34: duplicateStart ? 4 : 13,
        35: 20,
        37: 36,
      };
      final gaps = {
        if (duplicateStart) 4,
        17,
        18,
        19,
        29,
        30,
        31,
        32,
        43,
        44,
        45,
        46,
      };
      const windows = [
        (0, 1, 5),
        (1, 5, 19),
        (2, 18, 32),
        (3, 31, 45),
        (4, 44, 58),
        (5, 50, 58),
        (4, 37, 51),
        (3, 23, 37),
        (2, 10, 24),
        (1, 1, 10),
      ];
      for (
        var pass = 0;
        pass < (example == 'fresh live image' ? 3 : 2);
        pass++
      ) {
        final cold = pass > 0;
        final b = _Bridge(dir.path);
        final r = await _start(b);
        var serial = 0, step = 0;
        final restored = <int>[];
        final refs = <int>[];
        final direct = <int>[];
        final narrow = example.startsWith('one-row joins');
        final stopped = example == 'one-row joins stopped before confirmation';
        final unconfirmed =
            example == 'one-row joins after an unnumbered return';
        final changedEnd = example == 'one-row joins after a changed ending';
        final retired = stopped || unconfirmed || changedEnd;
        final retention =
            retired ||
            example == 'one-row joins without new pictures on restart' ||
            example == 'one-row joins with no images on return' ||
            example == 'one-row joins with conflicting images';
        final quiet = example == 'one-row joins with no images on return';
        final conflict = example == 'one-row joins with conflicting images';
        final edited =
            example == 'edited return' ||
            example == 'one-row joins with an edited return';
        void snapshot() {
          for (final n in gaps) {
            final row = r.libraryRows[n - 1];
            final image = r.thumbnail(row);
            if (image == null) continue;
            expect(
              image,
              variant(
                cold && example == 'fresh live image' && n == 43 ? 99 : n,
              ),
              reason: 'row $n',
            );
            restored.add(n);
          }
        }

        b.reply = (q) {
          if (q['section'] case final String section) {
            final data = _frame(section, 'folders${serial++}', [
              if (section == 'Playlists') 0,
            ]);
            if (section == 'Playlists' && cold && example == 'new parent') {
              data['items'][0]['position'] = 9;
            }
            r.accept(apple(frame: data));
            return;
          }
          final i = step++;
          final (page, base, limit) = windows[i];
          if (i == 5 && !narrow) snapshot();
          final back = i >= 6;
          final first =
              example == 'one-row joins with a clipped boundary' && i == 8
              ? 21
              : (example == 'one repeated anchor' && page == 3 ||
                        narrow && page >= 2 && page <= 4) &&
                    !back
              ? base + 1
              : base;
          final data = _frame(
            '',
            'view-$cold-$i',
            [for (int n = first; n <= limit; n++) n],
            page: page,
            from: q['parent'] as String,
            playlist: 'Track 0',
            more: page != 5,
            gaps: retention && (cold || back && quiet)
                ? {for (int n = first; n <= limit; n++) n}
                : back && !cold
                ? {}
                : gaps,
          );
          if (i == 0) data.addAll(_image(92));
          for (final (offset, row) in (data['items'] as List<Json>).indexed) {
            final n = first + offset;
            final id = example == 'ambiguous join' && n == 21
                ? 18
                : example == 'ambiguous join' && n == 22
                ? 19
                : repeated[n] ?? n;
            row['title'] = 'Track $id';
            row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
            if (page != 0 && i != 9 ||
                i == 9 && (unconfirmed && !cold || lostPositions) ||
                i == 9 &&
                    (example == 'one repeated anchor' ||
                        example == 'one-row joins with no confirmed opening') ||
                example == 'no opening positions' ||
                example == 'incomplete opening' && n == 4) {
              row.remove('position');
            } else if (cold && example == 'changed offset') {
              row['position'] = n + 2;
            }
            if (cold && changedEnd && n == 57) {
              row['subtitle'] = 'Different version';
            }
            if (cold && example == 'changed prefix' && n == 2) {
              row['subtitle'] = 'Edited';
            }
            if (cold && example == 'different following song' && n == 20) {
              row['subtitle'] = 'Other';
            }
            if (cold &&
                example == 'one-row joins with a different tail' &&
                n == 57) {
              row['subtitle'] = 'Changed last part';
            }
            if ((example == 'reused control' ||
                    example == 'one-row joins with a reused control') &&
                i == 2 &&
                n == 28) {
              row['id'] = 'ui:view-$cold-1:6';
            }
            if (pass == 1 && example == 'fresh live image' && n == 43) {
              row.addAll(_image(99));
            }
            if (back && !cold && conflict && n == 24) {
              row.addAll(_image(99));
            }
            if (back && edited && n == (narrow ? 7 : 40)) {
              row['subtitle'] = 'Changed';
            }
            if (back && example == 'missing left neighbour' && n == 23) {
              row['subtitle'] = 'Changed';
            }
            if (back && example == 'missing right neighbour' && n == 24) {
              row['subtitle'] = 'Changed';
            }
            if (back && gaps.contains(n) && row['thumbKey'] != null) {
              refs.add(n);
            }
          }
          if (back) direct.add(i);
          if (stopped && !cold && i == 9) r.stopArtworkSync();
          r.accept(apple(frame: data));
          if (i == 5 && narrow) {
            snapshot();
            if (cold && retired) {
              for (final n in [20, 24, 29, 43, 51, 58]) {
                expect(
                  r.thumbnail(r.libraryRows[n - 1]),
                  isNull,
                  reason: 'Discard a provisional match on row $n',
                );
              }
            } else if (cold && retention) {
              for (var n = 1; n <= 58; n++) {
                // The two consecutive copies have different pictures.
                final unknown =
                    n == 36 ||
                    n == 37 ||
                    (quiet && gaps.contains(n)) ||
                    (conflict && n == 24);
                expect(
                  r.thumbnail(r.libraryRows[n - 1]),
                  unknown ? isNull : variant(n),
                  reason: 'Cold row $n',
                );
              }
            }
          }
        };
        final ok = await r.syncArtwork(r.artworkGesture);
        await r.covers.settled;
        _readOnly(b);
        if (stopped && !cold) {
          expect(ok, isFalse);
          expect(direct, [6, 7, 8, 9]);
          continue;
        }
        if (edited ||
            example.startsWith('missing ') ||
            example == 'one-row joins with a clipped boundary') {
          expect(ok, isFalse);
          expect(direct, isNotEmpty);
          expect(r.artworkProgress?.gaps, greaterThan(0));
          break;
        }
        expect(ok, isTrue);
        expect(r.artworkProgress?.total, 59);
        final blocked = const {
          'ambiguous join',
          'one repeated anchor',
          'one-row joins with no confirmed opening',
          'one-row joins with a reused control',
          'no opening positions',
          'incomplete opening',
          'reused control',
        }.contains(example);
        if (!cold) {
          expect(restored, isEmpty);
          if (quiet || unconfirmed || lostPositions) {
            expect(r.artworkProgress?.gaps, gaps.length);
          } else if (blocked) {
            expect(r.artworkProgress?.gaps, greaterThanOrEqualTo(7));
          } else {
            expect(refs.toSet(), gaps);
            expect(r.artworkProgress?.gaps, 0);
          }
        } else if (lostPositions) {
          expect(restored, isEmpty);
          expect(r.artworkProgress?.gaps, gaps.length);
        } else if (retired) {
          expect(restored, isEmpty);
          expect(r.artworkProgress?.gaps, greaterThanOrEqualTo(gaps.length));
        } else if (retention) {
          expect(restored.toSet(), quiet ? isEmpty : gaps);
          expect(
            r.artworkProgress?.gaps,
            2 + (conflict ? 1 : 0) + (quiet ? gaps.length : 0),
          );
        } else if (duplicateStart ||
            example == 'distinct occurrences' ||
            example == 'one-row joins' ||
            example == 'fresh live image') {
          expect(restored.toSet(), gaps);
          expect(r.artworkProgress?.gaps, 0);
          expect(direct, isEmpty);
        } else if (!blocked) {
          expect(restored, isEmpty);
          expect(r.artworkProgress?.gaps, gaps.length);
        }
      }
    });
  }

  for (final example in [
    'five rows',
    'seven rows',
    'mirrored neighbours',
    'mirrored group',
    'mirrored with adjacent centre',
    'identical windows',
    'adjacent copies',
    'no centre',
    'clipped left',
    'clipped right',
    'changed before',
    'changed after',
    'different key',
  ]) {
    test('Wider playlist artwork context, $example', () async {
      final dir = await Directory.systemTemp.createTemp('artwork-groups-');
      addTearDown(() => dir.delete(recursive: true));
      final radius = switch (example) {
        'seven rows' => 2,
        'identical windows' => 3,
        _ => 1,
      };
      final recover = !const {
        'mirrored group',
        'mirrored with adjacent centre',
        'identical windows',
        'adjacent copies',
        'no centre',
        'clipped left',
        'clipped right',
      }.contains(example);
      for (final cold in [false, true]) {
        final b = _Bridge(dir.path);
        final r = await _start(b);
        final backStart = example == 'clipped left' ? 21 : 18;
        final backEnd = example == 'clipped right' ? 23 : 27;
        final parts = [
          (0, 1, 5),
          (1, 5, 14),
          (2, 14, 18),
          (3, 18, example == 'clipped right' ? 23 : 26),
          (4, example == 'clipped right' ? 23 : 26, 32),
          (3, backStart, backEnd),
          (2, 10, 21),
          (1, 1, 11),
        ];
        var step = 0, serial = 0, shown = false;
        b.reply = (request) {
          if (request['section'] case final String section) {
            final data = _frame(section, 'f-${serial++}', [
              if (section == 'Playlists') 0,
            ]);
            r.accept(apple(frame: data));
            return;
          }
          final j = step++;
          if (cold && j == 5) r.stopArtworkSync();
          final (page, start, end) = parts[j];
          final ids = [for (int i = start; i <= end; i++) i];
          final data = _frame(
            '',
            'w-$cold-$j',
            ids,
            from: request['parent'] as String,
            page: page,
            playlist: 'Track 0',
            more: j != 4,
            gaps: cold || j < 5 || example == 'no centre' ? {22} : {},
          );
          if (j == 0) data.addAll(_image(299));
          for (final row in data['items'] as List<Json>) {
            final n = row['position'] as int;
            final id = switch ((example, n)) {
              ('adjacent copies', 23) => 9,
              ('mirrored group', 24) => 20,
              ('mirrored with adjacent centre', 24) => 9,
              (_, 23) when example.startsWith('mirrored') => 8,
              _ => (n - 22).abs() <= radius ? n - 13 : n,
            };
            row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
            row['title'] = 'Track $id';
            if (page != 0) row.remove('position');
            if (cold) {
              if (example == 'changed before' && n == 4) row['title'] = 'Other';
              if (example == 'changed after' && n == 24) {
                row['subtitle'] = 'Other';
              }
              if (example == 'different key' && n == 22) {
                row['rowKey'] = 'a' * 32;
              }
            }
          }
          r.accept(apple(frame: data));
          if (j == 4) {
            final hit = r.thumbnail(r.libraryRows[21]);
            if (hit != null) {
              expect(hit, variant(22));
              shown = true;
            }
            expect(r.thumbnail(r.libraryRows[8]), variant(9));
          }
        };
        final ok = await r.syncArtwork(r.artworkGesture);
        await r.covers.settled;
        _readOnly(b);
        if (!cold) {
          expect(ok, isTrue);
          expect(shown, isFalse);
          expect(r.artworkProgress?.gaps, recover ? 0 : 1);
        } else {
          expect(
            shown,
            const {
              'five rows',
              'seven rows',
              'mirrored neighbours',
            }.contains(example),
          );
        }
      }
    });
  }

  // A distant duplicate can straddle a later pair of windows. Do not
  // let it retire every subsequent display-only match in a long list.
  for (final mode in [
    'far repeated song',
    'far repeated pair',
    'unavailable earlier song',
    'availability changed',
    'unavailable anchor',
    'unavailable near anchor',
    'unknown artist',
    'unavailable on return',
    'same anchor twice on next page',
    'unavailable next song',
    'incomplete list',
    'local repeat',
    'changed opening',
    'changed later row',
    'different playlist',
    'fresh photo',
    'missing overlap',
    'old id',
    'incomplete positions',
    'wrong session',
  ]) {
    test('Offline artwork beyond a repeated boundary, $mode', () async {
      final dir = await Directory.systemTemp.createTemp('later-pages-');
      addTearDown(() => dir.delete(recursive: true));
      final pair = mode == 'far repeated pair';
      final available = const {
        'far repeated song',
        'far repeated pair',
        'fresh photo',
        'unavailable earlier song',
        'unavailable next song',
      }.contains(mode);
      final first = pair ? 18 : 19;
      final windows = [
        (0, 1, 5),
        (1, 5, 12),
        (2, 11, 19),
        (3, mode == 'missing overlap' ? 20 : first, 27),
        (4, 26, 34),
        (5, 33, 40),
        (4, 25, 36),
        (3, 17, 28),
        (2, 8, 20),
        (1, 1, 10),
      ];
      for (final cold in [false, true]) {
        final b = _Bridge(dir.path);
        final r = await _start(b);
        var step = 0, serial = 0;
        final visible = <int>{};
        void inspect() {
          for (final i in [18, 19, 23, 24, 29, 30, 32, 35, 36, 38]) {
            final bytes = r.thumbnail(r.libraryRows[i - 1]);
            if (bytes != null) {
              expect(
                bytes,
                variant(mode == 'fresh photo' && cold && i == 24 ? 97 : i),
                reason: 'Row $i',
              );
              visible.add(i);
            }
          }
        }

        b.reply = (request) {
          if (request['section'] case final String name) {
            final frame = _frame(name, 'root-${serial++}', [
              if (name == 'Playlists') 0,
            ]);
            if (cold && mode == 'different playlist' && name == 'Playlists') {
              frame['items'][0]['position'] = 20;
            }
            r.accept(apple(frame: frame));
            return;
          }
          final stepNow = step++;
          if (stepNow == 6 && cold) {
            r.stopArtworkSync();
          }
          final (page, start, end) = windows[stepNow];
          final ids = [for (var i = start; i <= end; i++) i];
          final response = _frame(
            '',
            't-$cold-$stepNow',
            ids,
            page: page,
            from: request['parent'] as String,
            playlist: 'Track 0',
            more: stepNow != 5 || mode == 'incomplete list' && cold,
            gaps: cold
                ? ids.toSet()
                : stepNow >= 6
                ? {}
                : {18, 19, 23, 29, 30},
          );
          if (page == 0) response.addAll(_image(91));
          for (final (i, row) in (response['items'] as List<Json>).indexed) {
            final n = start + i;
            final id = n == 19
                ? (mode == 'local repeat' ? 14 : 8)
                : pair && n == 18
                ? 7
                : n == 30
                ? 9
                : mode == 'same anchor twice on next page' && n == 26
                ? 8
                : n;
            row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
            row['title'] = 'Track $id';
            if ((mode == 'unavailable earlier song' && n == 6) ||
                (mode == 'unavailable anchor' && n == 19) ||
                (mode == 'unavailable near anchor' && n == 20) ||
                (mode == 'availability changed' && n == 6 && !cold) ||
                (mode == 'unavailable on return' && n == 23 && stepNow >= 6) ||
                (mode == 'unavailable next song' && n == 37)) {
              row['playable'] = false;
            }
            if (mode == 'unknown artist' && n == 6) row['subtitle'] = '';
            if (page != 0 || n == 2 && mode == 'incomplete positions') {
              row.remove('position');
            }
            if (mode == 'old id' && stepNow == 3 && n == 24) {
              row['id'] = 'ui:t-$cold-2:16';
            }
            if (cold && mode == 'changed opening' && n == 3) {
              row['subtitle'] = 'New';
            }
            if (cold && mode == 'changed later row' && n == 22) {
              row['subtitle'] = 'Changed';
            }
            if (cold && mode == 'fresh photo' && n == 24) {
              row.addAll(_image(97));
            }
          }
          if (cold && mode == 'wrong session' && stepNow == 4) {
            response['scopeEpoch'] = 'other';
          }
          r.accept(apple(frame: response));
          if (stepNow == 5 && cold) inspect();
        };
        final ok = await r.syncArtwork(r.artworkGesture);
        await r.covers.settled;
        _readOnly(b);
        if (!cold) {
          if (mode == 'unavailable on return') {
            expect(ok, isFalse);
            expect(r.artworkProgress?.gaps, greaterThanOrEqualTo(1));
            break;
          }
          expect(ok, isTrue);
          expect(r.artworkProgress?.total, 41);
          if (available) {
            expect(r.artworkProgress?.gaps, lessThanOrEqualTo(2));
          }
        } else {
          if (mode == 'wrong session') {
            expect(ok, isFalse);
            expect(visible, isEmpty);
          } else if (available || mode == 'incomplete list') {
            expect(
              visible,
              containsAll([
                23,
                24,
                29,
                30,
                32,
                35,
                if (mode != 'unavailable next song') 36,
              ]),
            );
            if (mode == 'unavailable next song') {
              expect(visible, isNot(contains(36)));
            }
            expect(visible, isNot(contains(19)));
            if (pair) expect(visible, isNot(contains(18)));
            if (mode == 'incomplete list') expect(visible, isNot(contains(38)));
          } else {
            expect(visible.where((i) => i >= 23), isEmpty);
          }
        }
      }
    });
  }

  for (final mode in [
    'same picture',
    'different picture',
    'left only',
    'right only',
    'stale picture',
    'clipped pair',
    'changed tail',
    'replacement picture',
    'third copy',
    'another parent',
  ]) {
    test('Consecutive songs need the same live picture, $mode', () async {
      final dir = await Directory.systemTemp.createTemp('art-pair-');
      addTearDown(() => dir.delete(recursive: true));
      for (final cold in [false, true]) {
        final b = _Bridge(dir.path);
        final r = await _start(b);
        var serial = 0, step = 0;
        final shared = const {
          'same picture',
          'changed tail',
          'replacement picture',
          'another parent',
        }.contains(mode);
        b.reply = (q) {
          if (q['section'] case final String section) {
            final frame = _frame(section, 'folder${serial++}', [
              if (section == 'Playlists') 0,
            ]);
            if (section == 'Playlists' && cold && mode == 'another parent') {
              frame['items'][0]['position'] = 42;
            }
            r.accept(apple(frame: frame));
            return;
          }
          final i = step++;
          final (page, first, last) = [
            (0, 1, 5),
            (1, 5, 17),
            (2, 17, 25),
            (1, mode == 'clipped pair' ? 9 : 6, 19),
            (0, 1, 9),
          ][i];
          if (cold && i == 3) r.stopArtworkSync();
          final back = i >= 3;
          final data = _frame(
            '',
            'view-$cold-$i',
            [for (int n = first; n <= last; n++) n],
            from: q['parent'] as String,
            playlist: 'Track 0',
            page: page,
            more: i != 2,
            gaps: {10, 11},
          );
          if (i == 0) data.addAll(_image(200));
          for (final row in data['items'] as List<Json>) {
            final n = row['position'] as int;
            if (page != 0) row.remove('position');
            if (n == 11 || mode == 'third copy' && n == 22) {
              row['title'] = 'Track 10';
              row['rowKey'] = 'a'.padLeft(32, '0');
            }
            if (n == 10 || n == 11) {
              if (back &&
                  !(mode == 'left only' && n == 11 ||
                      mode == 'right only' && n == 10)) {
                row.addAll(_image(mode == 'different picture' ? n : 10));
              }
              if (!back &&
                  n == 10 &&
                  (mode == 'stale picture' ||
                      cold && mode == 'replacement picture')) {
                row.addAll(_image(89));
              }
            }
            if (cold && mode == 'changed tail' && n == 24) {
              row['title'] = 'Edited';
            }
          }
          r.accept(apple(frame: data));
          if (i == 2 && cold) {
            final visible = mode == 'same picture';
            expect(
              r.thumbnail(r.libraryRows[9]),
              visible
                  ? variant(10)
                  : mode == 'replacement picture' || mode == 'stale picture'
                  ? variant(89)
                  : isNull,
            );
            expect(
              r.thumbnail(r.libraryRows[10]),
              visible ? variant(10) : isNull,
            );
          }
        };
        final ok = await r.syncArtwork(r.artworkGesture);
        await r.covers.settled;
        _readOnly(b);
        if (!cold) {
          expect(ok, isTrue);
          expect(
            r.artworkProgress?.gaps,
            shared
                ? 0
                : mode == 'stale picture'
                ? 1
                : 2,
          );
        }
      }
    });
  }

  // Two lists with a nine-track final window. A long run of repeated
  // credits ends at two independent anchors. Only distinct rows can take
  // new images from that window. Its repeated rows keep their first images.
  for (final mode in [
    'inner and last anchors',
    'two final anchors',
    'split image delivery',
    'one numbered repeat',
    'three unique anchors',
    'interrupted numbered start',
    'missing last anchor',
    'previously seen ending',
    'different title',
    'stale controls',
    'overlapping previous window',
    'reordered repeat',
    'broken prefix',
    'repeated credit in window',
    'changed position',
    'missing context',
    'no unique inner anchor',
    'old opening',
    'lost parent',
    'disabled repeat',
  ]) {
    test('Dense repeats at the end of a playlist, $mode', () async {
      final b = _Bridge();
      final r = await _start(b);
      final long = mode == 'two final anchors';
      final labels = List.generate(long ? 68 : 30, (i) => i + 1);
      final repeats = long
          ? <int, int>{
              16: 3,
              21: 4,
              22: 6,
              29: 2,
              33: 5,
              37: 3,
              38: 15,
              39: 4,
              40: 18,
              41: 17,
              42: 19,
              43: 6,
              44: 30,
              45: 27,
              46: 28,
              47: 24,
              49: 25,
              50: 32,
              55: 35,
              56: 12,
              58: 9,
              59: 34,
              60: 1,
              61: 7,
              62: 10,
              63: 36,
              64: 8,
              65: 11,
              66: 5,
            }
          : <int, int>{22: 9, 24: 7, 25: 6, 26: 5, 27: 4, 28: 3, 29: 2};
      repeats.forEach((at, earlier) => labels[at - 1] = earlier);
      if (mode == 'one numbered repeat') {
        labels.setRange(25, 28, [10, 11, 12]);
      }
      if (mode == 'three unique anchors') labels[25] = 26;
      final windows = long
          ? [(1, 5), (5, 18), (18, 32), (32, 45), (45, 58), (58, 68), (60, 68)]
          : [(1, 5), (5, 18), (18, 30), (22, 30)];
      if (mode == 'missing last anchor') labels[29] = 11;
      if (mode == 'previously seen ending') labels[9] = 30;
      if (mode == 'no unique inner anchor') labels[22] = 10;
      if (mode == 'repeated credit in window') labels[23] = 9;
      final count = labels.length;
      final first = count - 8;
      final valid =
          long ||
          mode == 'inner and last anchors' ||
          mode == 'split image delivery' ||
          mode == 'three unique anchors';
      final unpictured = {first, count};
      var step = 0, serial = 0;
      b.reply = (q) {
        if (q['section'] case final String section) {
          r.accept(
            apple(
              frame: _frame(section, 'sec${serial++}', [
                if (section == 'Playlists') 0,
              ]),
            ),
          );
          return;
        }
        final i = step++;
        final (lo, hi) = windows[i];
        final tail = i == windows.length - 1;
        final data = _frame(
          '',
          'dense$i',
          [for (int n = lo; n <= hi; n++) n],
          from: q['parent'] as String,
          page: i,
          more: !tail,
          playlist: 'Track 0',
          gaps: tail ? {} : unpictured,
        );
        if (i == 0) data.addAll(_image(310));
        final rows = data['items'] as List<Json>;
        for (final row in rows) {
          final n = row['position'] as int;
          final id = labels[n - 1];
          row['title'] = 'Track $id';
          row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
          if (i != 0 || mode == 'interrupted numbered start') {
            row.remove('position');
          }
          if (mode == 'broken prefix' && i == 1 && n == 8) row['subtitle'] = '';
          if (tail && n != count) row.addAll(_image(n + 400));
        }
        if (tail) {
          switch (mode) {
            case 'different title':
              rows[4]['title'] = 'Else';
            case 'stale controls':
              rows[4]['id'] = 'ui:dense1:7';
            case 'overlapping previous window':
              data['revision'] = 'dense1';
            case 'reordered repeat':
              rows.insert(2, rows.removeAt(5));
            case 'changed position':
              rows[2]['position'] = 1;
            case 'missing context':
              rows[2]['subtitle'] = '';
            case 'old opening':
              data['applePlaylistFirstRead'] = true;
            case 'lost parent':
              data['requestedParent'] = 'wrong';
            case 'disabled repeat':
              rows[2]['playable'] = false;
          }
        }
        if (tail && mode == 'split image delivery') {
          r.accept(
            apple(
              frame: {
                ...data,
                'items': [
                  for (final row in rows) Json.of(row)..remove('thumb'),
                ],
              },
            ),
          );
          expect(r.thumbnail(r.libraryRows.last), isNull);
        }
        r.accept(apple(frame: data));
        if (tail && valid) {
          expect(r.libraryRows, hasLength(count));
          for (int n = first; n <= count; n++) {
            final repeated = labels.where((v) => v == labels[n - 1]).length > 1;
            if (repeated) {
              expect(
                r.covers.lookup(player, digest(variant(n + 400))),
                isNull,
                reason: 'ambiguous payload $n',
              );
            }
            expect(
              r.thumbnail(r.libraryRows[n - 1]),
              n == first
                  ? isNull
                  : variant(n == count || repeated ? n : n + 400),
              reason: 'row $n',
            );
          }
        }
      };
      final ok = await r.syncArtwork(r.artworkGesture);
      _readOnly(b);
      expect(ok, valid);
      expect(step, windows.length);
      expect(r.artworkProgress?.total, 1 + count);
      expect(r.artworkProgress?.gaps, valid ? 1 : 2);
      expect(r.pausedArtworkPlaylist, valid ? isNull : 1);
    });
  }

  // Synthetic 108-row playlist with the repeated credits observed on the
  // Pixel. The last two labels coincide. They are not a shared cover.
  for (final scenario in [
    'already pictured',
    'different cover bytes',
    'one missing',
    'both missing',
    'stale row',
    'other collection',
    'changed order',
    'changed action',
    'removed number',
    'triple ending',
    'earlier copy',
    'broken prefix',
    'one anchor',
    'duplicate anchor',
    'pair with a new control',
    'renewed folder',
    'search',
    'different previous',
    'different epoch',
    'return to opening',
    'changed artist',
    'hidden credit',
    'changed first key',
    'different first song',
    'changed first action',
    'recycled revision',
  ]) {
    test('Two equal labels at the playlist end, $scenario', () async {
      final b = _Bridge();
      final r = await _start(b);
      final repeats = {
        87: 86,
        93: 86,
        95: 1,
        96: 60,
        97: 54,
        98: 55,
        100: 57,
        103: 59,
        108: 107,
        if (scenario == 'triple ending') 106: 107,
        if (scenario == 'earlier copy') 77: 107,
        if (scenario == 'duplicate anchor') 75: 106,
      };
      final windows = [
        (1, 5),
        (5, 19),
        (19, 32),
        (32, 45),
        (45, 58),
        (58, 72),
        (72, 85),
        (85, 98),
        (98, 108),
        (scenario == 'one anchor' ? 106 : 100, 108),
      ];
      var step = 0, sequence = 0;
      final gaps = {
        104,
        if (scenario == 'one missing' || scenario == 'both missing') 107,
        if (scenario == 'both missing') 108,
      };
      const accepted = {
        'already pictured',
        'different cover bytes',
        'one missing',
        'both missing',
      };
      b.reply = (q) {
        if (q['section'] case final String section) {
          r.accept(
            apple(
              frame: _frame(section, 'item${sequence++}', [
                if (section == 'Playlists') 0,
              ]),
            ),
          );
          return;
        }
        final i = step++;
        final (start, end) = windows[i];
        final tail = i == windows.length - 1;
        final data = _frame(
          '',
          'clip$i',
          [for (var n = start; n <= end; n++) n],
          page: i,
          from: q['parent'] as String,
          playlist: 'Track 0',
          more: !tail,
          gaps: tail ? {} : gaps,
        );
        if (i == 0) data.addAll(_image(300));
        final items = data['items'] as List<Json>;
        for (final row in items) {
          final n = row['position'] as int;
          final id = repeats[n] ?? n;
          row['title'] = 'Track $id';
          row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
          if (i > 0 || scenario == 'broken prefix') row.remove('position');
          if (n == 107 && scenario == 'removed number' && !tail) {
            row['trackNumber'] = 9;
          }
          if (tail && n >= 107 && scenario != 'already pictured') {
            row.addAll(_image(400 - n));
          }
        }
        if (tail) {
          switch (scenario) {
            case 'pair with a new control':
              data['playlistShuffleId'] = 'ui:extra';
            case 'renewed folder':
              data['viewRevision'] = 'clip8';
            case 'search':
              data['appleSongSearch'] = true;
            case 'different previous':
              data['previousId'] = 'ui:clip4:previous';
            case 'different epoch':
              data['scopeEpoch'] = 'another';
            case 'return to opening':
              data['applePlaylistReturn'] = true;
            case 'changed artist':
              items.last['subtitle'] = 'Another';
            case 'hidden credit':
              items.first['subtitle'] = '';
            case 'changed first key':
              items.first['rowKey'] = 'a' * 32;
            case 'different first song':
              items.first['rowKey'] = 'b' * 32;
              items.first['title'] = 'New recording';
            case 'changed first action':
              items.first['playable'] = false;
            case 'recycled revision':
              data['revision'] = 'clip3';
            case 'stale row':
              items.last['id'] = 'ui:clip3:43';
            case 'other collection':
              data['collectionId'] = 'another';
            case 'changed order':
              items.insert(3, items.removeAt(2));
            case 'changed action':
              items.last['playable'] = false;
          }
        }
        r.accept(apple(frame: data));
        if (tail && accepted.contains(scenario)) {
          expect(r.libraryRows, hasLength(108));
          for (final n in [107, 108]) {
            expect(
              r.covers.lookup(player, digest(variant(400 - n))),
              isNull,
              reason: 'ambiguous payload $n',
            );
            expect(
              r.thumbnail(r.libraryRows[n - 1]),
              gaps.contains(n) ? isNull : variant(n),
            );
          }
        }
      };
      final result = await r.syncArtwork(r.artworkGesture);
      _readOnly(b);
      expect(step, windows.length);
      expect(result, accepted.contains(scenario));
      expect(r.artworkProgress?.total, 109);
      if (result) {
        expect(r.artworkProgress?.gaps, gaps.length - 1);
        expect(r.artworkBookmark, isNull);
      } else {
        expect(r.artworkProgress?.gaps, gaps.length);
        expect(r.pausedArtworkPlaylist, 1);
      }
    });
  }

  // The second instance of the opening song and a repeated seam are
  // different recordings from their earlier namesakes. Neither can use
  // the first instance or its neighbours as a source of artwork.
  for (final mode in [
    'confirmed',
    'no photos',
    'stopped',
    'no opening',
    'changed ending',
    'changed opening',
    'changed return',
    'clipped left',
    'clipped right',
    'new live images',
    'third copies',
    'repeated context',
    'same neighbour',
    'stale image hash',
    'conflicting crop before',
    'conflicting crop after',
    'agreeing crop',
  ]) {
    test('Return-only artwork for repeated labels, $mode', () async {
      final dir = await Directory.systemTemp.createTemp('return-art-');
      addTearDown(() => dir.delete(recursive: true));
      // One ambiguous seam at 32 requires a return. At 58 the earlier
      // occurrence lies outside both adjacent views.
      final repeats = {
        19: 1,
        32: 20,
        58: 33,
        if (mode == 'third copies') ...{8: 1, 10: 33},
        if (mode == 'repeated context') ...{17: 18, 60: 57},
        if (mode == 'same neighbour') ...{2: 20, 34: 59},
      };
      final windows = [
        (0, 1, 5),
        (1, 5, 18),
        (2, 18, 32),
        (3, 32, 45),
        (4, 45, 58),
        (5, 58, 71),
        (6, 71, 84),
        (7, 76, 84),
        (6, mode == 'conflicting crop before' ? 58 : 63, 77),
        (5, mode == 'clipped left' ? 57 : 50, 64),
        (
          4,
          37,
          mode == 'clipped left'
              ? 57
              : mode.endsWith('crop after') || mode == 'agreeing crop'
              ? 58
              : 51,
        ),
        (3, mode == 'clipped right' ? 20 : 23, 37),
        (2, 10, mode == 'clipped right' ? 20 : 24),
        (1, 1, 10),
      ];
      for (final cold in [false, true]) {
        final b = _Bridge(dir.path);
        final r = await _start(b);
        var step = 0, sectionNumber = 0;
        final saved = <int, List<int>?>{};
        b.reply = (q) {
          if (q['section'] case final String section) {
            r.accept(
              apple(
                frame: _frame(section, 'sec${sectionNumber++}', [
                  if (section == 'Playlists') 0,
                ]),
              ),
            );
            return;
          }
          final i = step++;
          final (page, lo, hi) = windows[i];
          final returning = i >= 8;
          final fresh = cold && mode == 'new live images';
          final provide = !cold && returning && mode != 'no photos';
          final response = _frame(
            '',
            'r$i',
            [for (int n = lo; n <= hi; n++) n],
            page: page,
            from: q['parent'] as String,
            playlist: 'Track 0',
            more: page != 7,
            gaps: {19, 58},
          );
          if (i == 0) response.addAll(_image(300));
          for (final row in response['items'] as List<Json>) {
            final n = row['position'] as int;
            final id = repeats[n] ?? n;
            row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
            row['title'] = 'Track $id';
            if (page != 0 && (lo != 1 || mode == 'no opening')) {
              row.remove('position');
            }
            if (cold &&
                    (mode == 'changed ending' && n == 83 ||
                        mode == 'changed opening' && n == 3) ||
                !cold && returning && mode == 'changed return' && n == 31) {
              row['subtitle'] = 'Another edition';
            }
            if ((n == 19 || n == 58) && (provide || fresh)) {
              row.addAll(_image(fresh ? n + 400 : n));
              if (mode == 'stale image hash') row['thumbKey'] = 'a' * 64;
              if (n == 58 &&
                  ((mode == 'conflicting crop before' && i == 8) ||
                      (mode == 'conflicting crop after' && i == 10))) {
                row.addAll(_image(358));
              }
            }
          }
          if (i == 13 && mode == 'stopped' && !cold) r.stopArtworkSync();
          r.accept(apple(frame: response));
          if (i == 7) {
            for (final n in [19, 58]) {
              saved[n] = r.thumbnail(r.libraryRows[n - 1]);
            }
          }
        };
        final done = await r.syncArtwork(r.artworkGesture);
        _readOnly(b);
        await r.covers.settled;
        expect(saved.keys, containsAll([19, 58]));
        if (!cold) {
          expect(saved.values, everyElement(isNull));
          expect(done, mode != 'stopped' && mode != 'changed return');
        } else {
          expect(done, isTrue);
          for (final n in [19, 58]) {
            final expected =
                mode == 'confirmed' ||
                mode == 'agreeing crop' ||
                (mode.startsWith('conflicting crop') && n == 19) ||
                (mode == 'clipped left' && n == 19) ||
                (mode == 'clipped right' && n == 58);
            expect(
              saved[n],
              mode == 'new live images'
                  ? variant(n + 400)
                  : expected
                  ? variant(n)
                  : isNull,
              reason: 'row $n',
            );
          }
        }
      }
    });
  }

  // 84 rows ending in a nine-row scroll. Four of the final nine
  // repeat earlier songs, three within the preceding viewport.
  for (final sample in [
    'stable',
    'unrelated earlier repeat',
    'repeat of opening',
    'stale screen',
    'stale previous row',
    'reused scroll from opening',
    'edited last',
    'reordered middle',
    'duplicate on tail',
    'same complete suffix',
    'changed identity',
    'changed epoch',
    'changed action',
    'no numbered start',
    'different first',
    'different last',
    'unknown credit',
    'short previous',
    'edited position',
    'wrong header',
  ]) {
    test('Repeated songs on a final artwork scroll, $sample', () async {
      final b = _Bridge();
      final r = await _start(b);
      final repeats = <int, int>{
        19: 1,
        24: 4,
        23: 12,
        30: 26,
        31: 27,
        32: 20,
        38: 15,
        40: 18,
        41: 17,
        43: 16,
        47: 42,
        48: 39,
        49: 34,
        51: 11,
        52: 13,
        55: 15,
        57: 14,
        58: 33,
        60: 29,
        61: 9,
        62: 2,
        63: 8,
        65: 7,
        66: 5,
        75: 70,
        79: 74,
        80: 73,
        81: 69,
        83: 72,
        if (sample == 'unrelated earlier repeat') 67: 3,
        if (sample == 'repeat of opening') 78: 1,
        if (sample == 'duplicate on tail') 82: 74,
        if (sample == 'different first') 76: 68,
        if (sample == 'different last') 84: 68,
        if (sample == 'same complete suffix')
          for (int i = 0; i < 9; i++)
            46 + i: [76, 77, 78, 74, 73, 69, 82, 72, 84][i],
      };
      const windows = [
        (1, 5),
        (5, 18),
        (18, 32),
        (32, 45),
        (45, 58),
        (58, 71),
        (71, 84),
        (76, 84),
      ];
      var step = 0, serial = 0;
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
        final i = step++;
        final (start, end) = windows[i];
        final data = _frame(
          '',
          'q$i',
          [for (var n = start; n <= end; n++) n],
          page: i,
          from: q['parent'] as String,
          playlist: 'Track 0',
          more: i != 7,
          gaps: {
            if (i < 7) ...[82, 83, 84],
          },
        );
        if (i == 0) data.addAll(_image(97));
        for (final row in data['items'] as List<Json>) {
          final n = row['position'] as int;
          final id = repeats[n] ?? n;
          row['title'] = 'Track $id';
          row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
          if (i > 0 || sample == 'no numbered start') row.remove('position');
          if (sample == 'unknown credit' && n == 81) row['subtitle'] = '';
        }
        if (i == 7) {
          final rows = data['items'] as List<Json>;
          switch (sample) {
            case 'stale screen':
              data['revision'] = 'q3';
            case 'stale previous row':
              rows[1]['id'] = 'ui:q6:72';
            case 'reused scroll from opening':
              data['previousId'] = 'ui:q2:scroll';
            case 'edited last':
              rows.last['title'] = 'Another';
            case 'reordered middle':
              rows.insert(4, rows.removeAt(3));
            case 'changed identity':
              rows[3]['rowKey'] = 'a' * 32;
            case 'changed epoch':
              data['scopeEpoch'] = 'older';
            case 'changed action':
              rows[1]['playable'] = false;
            case 'short previous':
              data.remove('previousId');
            case 'edited position':
              rows[1]['position'] = 43;
            case 'wrong header':
              data['title'] = 'Other folder';
          }
        }
        r.accept(apple(frame: data));
      };
      final ok = await r.syncArtwork(r.artworkGesture);
      _readOnly(b);
      expect(step, 8);
      final valid = sample == 'stable' || sample == 'unrelated earlier repeat';
      expect(ok, valid);
      expect(r.artworkProgress?.total, 85);
      if (valid) {
        expect(r.artworkProgress?.gaps, 0);
        expect(r.artworkBookmark, isNull);
      } else {
        expect(r.pausedArtworkPlaylist, 1);
        expect(r.artworkProgress?.gaps, 3);
      }
    });
  }

  // Measured shape of the 58-track playlist. The fold repeats the final
  // nine rows. Reverse scrolls have different boundaries and the source
  // supplies positions again at the top. All test data is synthetic.
  test(
    'A numbered return closes a long playlist after a short last scroll',
    () async {
      final b = _Bridge();
      final r = await _start(b);
      const windows = [
        (0, 1, 5),
        (1, 5, 19),
        (2, 18, 32),
        (3, 31, 45),
        (4, 44, 58),
        (5, 50, 58),
        (4, 37, 51),
        (3, 23, 37),
        (2, 10, 24),
        (1, 1, 10),
      ];
      var step = 0, serial = 0;
      b.reply = (request) {
        if (request['section'] case final String section) {
          r.accept(
            apple(
              frame: _frame(section, 'grid${serial++}', [
                if (section == 'Playlists') 0,
              ]),
            ),
          );
          return;
        }
        final (page, first, last) = windows[step];
        final response = _frame(
          '',
          'window$step',
          [for (int i = first; i <= last; i++) i],
          from: request['parent'] as String,
          page: page,
          playlist: 'Track 0',
          more: page != 5,
          gaps: {
            if (step < 9) ...[4, 6],
            if (step < 5) ...[56, 57, 58],
          },
        );
        if (step == 0) response.addAll(_image(88));
        if (step > 0 && step < 9) {
          for (final row in response['items'] as List<Json>) {
            row.remove('position');
          }
        }
        step++;
        r.accept(apple(frame: response));
      };
      expect(await r.syncArtwork(r.artworkGesture), isTrue);
      expect(step, windows.length);
      expect(r.artworkProgress?.gaps, 0);
      expect(r.artworkProgress?.total, 59);
      expect(r.pausedArtworkPlaylist, isNull);
      _readOnly(b);
    },
  );
  for (final sample in [
    'same numbered row',
    'changed position',
    'new thumbnail',
    'duplicate credit',
    'changed row key',
    'new playlist thumbnail',
    'orphaned image',
  ]) {
    test(
      'A second offline scan handles a saved Songs picture, $sample',
      () async {
        final dir = await Directory.systemTemp.createTemp('artwork-second-');
        addTearDown(() => dir.delete(recursive: true));
        final first = _Bridge(dir.path);
        final app = await _start(first);
        final original = _frame('Songs', 'earlier', [17, 18]);
        original['items'][0]['rowKey'] = 'e4382d1510887f0db58ba98c8900a9f4';
        final firstPages = [
          _frame('Playlists', 'root', []),
          original,
          _frame('Albums', 'albums', []),
          _frame('Artists', 'artists', []),
        ];
        first.reply = (_) => app.accept(apple(frame: firstPages.removeAt(0)));
        expect(await app.syncArtwork(app.artworkGesture), isTrue);
        expect(firstPages, isEmpty);
        expect(app.artworkProgress?.gaps, 0);
        _readOnly(first);
        await app.covers.settled;
        final b = _Bridge(dir.path);
        final r = await _start(b);
        final root = _frame('Playlists', 'root', [0]);
        final songs = _frame('Songs', 'list', [17, 18], gaps: {17});
        final detail = _frame(
          '',
          'tracks',
          [17, 20],
          from: 'ui:new:0',
          playlist: 'Track 0',
          gaps: {17},
        )..addAll(_image(92));
        final source = songs['items'][0] as Json;
        final target = detail['items'][0] as Json;
        source['rowKey'] = 'e4382d1510887f0db58ba98c8900a9f4';
        target['rowKey'] = '097beb49b76ee28a8ddc90e82b5ac2fc';
        target['position'] = 1;
        final previous = CoverStore.slot('Songs', source);
        expect(r.covers.lookup(player, '', slot: previous), variant(17));
        switch (sample) {
          case 'changed position':
            source['position'] = 16;
          case 'new thumbnail':
            source.addAll(_image(45));
          case 'duplicate credit':
            songs['items'][1]['title'] = source['title'];
          case 'changed row key':
            source['rowKey'] = '6' * 32;
          case 'new playlist thumbnail':
            target.addAll(_image(61));
          case 'orphaned image':
            source['thumb'] = _image(45)['thumb'];
        }
        final pages = [
          root,
          songs,
          _frame('Playlists', 'new', [0]),
          detail,
          _frame('Albums', 'albums', []),
          _frame('Artists', 'artists', []),
        ];
        b.reply = (_) => r.accept(apple(frame: pages.removeAt(0)));
        expect(await r.syncArtwork(r.artworkGesture), isTrue);
        expect(b.requests, hasLength(6));
        expect(pages, isEmpty);
        _readOnly(b);
        final offline = CoverStore(() async => dir.path);
        await offline.start();
        final folder = CoverStore.slot('Playlists', root['items'][0] as Json);
        final slot = CoverStore.playlistTrackSlot(folder, target);
        final expected = switch (sample) {
          'same numbered row' => variant(17),
          'new thumbnail' => variant(45),
          'new playlist thumbnail' => variant(61),
          _ => null,
        };
        expect(
          offline.lookup(player, '', slot: previous),
          sample == 'new thumbnail' ? variant(45) : variant(17),
        );
        expect(offline.lookup(player, '', slot: slot), expected);
        expect(
          r.artworkProgress?.gaps,
          expected != null
              ? 0
              : sample == 'duplicate credit'
              ? 1
              : 2,
        );
        expect(offline.lookup(other, '', slot: slot), isNull);
      },
    );
  }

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

  for (final variation in [
    'same epoch',
    'Apple layout',
    'duplicate song',
    'duplicate track',
    'different source key',
    'different playlist key',
    'updated source image',
    'missing file',
    'corrupted file',
    'older receipt',
    'blocked save',
    'expired epoch',
    'fresh image',
    'stopped twice',
    'deleted jpeg',
    'prior list changed',
    'second player',
    'other pass',
    'start over',
    'clear',
  ]) {
    test('Local song proof after restart, $variation', () async {
      final dir = await Directory.systemTemp.createTemp('art-local-');
      addTearDown(() => dir.delete(recursive: true));
      final cache = File.fromUri(dir.uri.resolve('artwork-songs-v1.json'));
      final mark = File.fromUri(dir.uri.resolve('artwork-progress-v1.json'));
      if (variation == 'blocked save') {
        await Directory('${cache.path}.tmp').create();
      }
      var b = _Bridge(dir.path);
      var r = await _start(b);
      var serial = 0, stops = 0, reads = 0, songs = 0;
      final source = _frame('Songs', 'songs', [17, 18]);
      final original = source['items'][0] as Json;
      if (variation == 'duplicate song') {
        source['items'][1]['title'] = original['title'];
      }
      final layout = const {
        'Apple layout',
        'different source key',
        'different playlist key',
      }.contains(variation);
      if (layout) {
        original['rowKey'] = variation == 'different source key'
            ? '4' * 32
            : 'e4382d1510887f0db58ba98c8900a9f4';
      }
      final songSlot = CoverStore.slot('Songs', original);
      var epoch = 'live-${Remote.appleMusic}';
      Json result(Json f) {
        f['scopeEpoch'] = epoch;
        final value = apple(frame: f);
        value['state']['sourceEpoch'] = epoch;
        return value;
      }

      String? target;
      void serve(Json q) {
        final rev = 'fresh-${serial++}';
        if (q['section'] case final String section) {
          if (section == 'Songs') {
            songs++;
            r.accept(result(songs == 1 ? source : _frame('Songs', rev, [45])));
          } else {
            final root = _frame(section, rev, [if (section == 'Playlists') 0]);
            if (section == 'Playlists') {
              if (stops > 0 && variation == 'prior list changed') {
                root['items'][0]['position'] = 33;
              }
              target = CoverStore.slot('Playlists', root['items'][0] as Json);
            }
            r.accept(result(root));
          }
          return;
        }
        reads++;
        if (stops == 0 || stops == 1 && variation == 'stopped twice') {
          stops++;
          r.stopArtworkSync();
          return;
        }
        final page = _frame(
          '',
          rev,
          [17, 19],
          from: q['parent'] as String,
          playlist: 'Track 0',
          gaps: {17},
        )..addAll(_image(60));
        final row = page['items'][0] as Json;
        if (variation == 'fresh image') row.addAll(_image(67));
        if (layout) {
          row['rowKey'] = variation == 'different playlist key'
              ? '5' * 32
              : '097beb49b76ee28a8ddc90e82b5ac2fc';
        }
        if (variation == 'duplicate track') {
          page['items'][1]['title'] = row['title'];
        }
        target = CoverStore.playlistTrackSlot(target!, row);
        r.accept(result(page));
      }

      b.reply = serve;
      expect(await r.syncArtwork(r.artworkGesture), isFalse);
      await r.covers.settled;
      expect(r.pausedArtworkPlaylist, 1);
      expect(
        await cache.exists(),
        !const {'blocked save', 'duplicate song'}.contains(variation),
      );
      _readOnly(b);
      if (await cache.exists()) {
        final data = await cache.readAsBytes();
        final text = latin1.decode(data);
        for (final value in [
          'Track 17',
          'Artist',
          'ui:',
          player,
          epoch,
          'fresh-',
          'Playlists',
          'appleMusic',
        ]) {
          expect(text, isNot(contains(value)));
        }
      }
      switch (variation) {
        case 'deleted jpeg':
          final key = digest(variant(17));
          final files = dir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('-$key.jpg'))
              .toList();
          expect(files, isNotEmpty);
          for (final f in files) {
            await f.delete();
          }
        case 'updated source image':
          r.covers.acceptPreview(
            player,
            digest(variant(61)),
            base64Encode(variant(61)),
            slot: songSlot,
          );
          await r.covers.settled;
        case 'corrupted file':
          final bytes = await cache.readAsBytes();
          bytes[bytes.length ~/ 2] ^= 1;
          await cache.writeAsBytes(bytes);
        case 'missing file':
          await cache.delete();
        case 'expired epoch':
          epoch = 'another';
        case 'older receipt':
          final data = jsonDecode(await mark.readAsString()) as Map;
          final key = data.keys.single;
          final old = (data[key][0] as List).take(8).toList();
          data[key] = [
            old,
            digest(utf8.encode(jsonEncode([key, ...old]))),
          ];
          await mark.writeAsString(jsonEncode(data));
        case 'second player':
          final next = await _start(_Bridge(dir.path));
          next.accept(
            apple(scope: other, frame: _frame('Playlists', 'another', [0])),
          );
          await next.covers.start();
          expect(next.artworkBookmark, isNull);
          expect(next.covers.lookup(other, digest(variant(17))), isNull);
          await next.covers.settled;
          return;
        case 'other pass':
          final data = jsonDecode(await mark.readAsString()) as Map;
          final key = data.keys.single;
          final v = data[key][0] as List;
          v[8] = '3' * 64;
          data[key] = [
            v,
            digest(utf8.encode(jsonEncode([key, ...v]))),
          ];
          await mark.writeAsString(jsonEncode(data));
        case 'clear':
          await r.covers.clear();
          expect(await cache.exists(), isFalse);
          expect(await mark.exists(), isFalse);
          expect(r.artworkBookmark, isNull);
          return;
      }
      for (
        var attempt = 0;
        attempt < (variation == 'stopped twice' ? 2 : 1);
        attempt++
      ) {
        b = _Bridge(dir.path);
        r = await _start(b);
        await r.covers.start();
        if (variation == 'expired epoch') {
          r.accept(result(_frame('Playlists', 'reload', [0])));
        }
        expect(r.pausedArtworkPlaylist, 1);
        expect(b.calls, isEmpty);
        b.reply = serve;
        final ok = await r.syncArtwork(
          r.artworkGesture,
          restart: variation == 'start over',
        );
        await r.covers.settled;
        _readOnly(b);
        expect(b.requests.first['section'], 'Playlists');
        if (variation == 'prior list changed') {
          expect(ok, isFalse);
          expect(reads, 1);
          expect(r.artworkPauseReason, contains('changed'));
          return;
        }
        if (variation == 'stopped twice' && attempt == 0) {
          expect(ok, isFalse);
          expect(await cache.exists(), isTrue);
          continue;
        }
        expect(ok, isTrue);
      }
      expect(songs, variation == 'start over' ? 2 : 1);
      final match = const {
        'same epoch',
        'Apple layout',
        'stopped twice',
      }.contains(variation);
      final own = variation == 'fresh image';
      expect(r.artworkProgress?.gaps, match || own ? 0 : 1);
      expect(
        r.covers.lookup(player, '', slot: target!),
        match
            ? variant(17)
            : own
            ? variant(67)
            : null,
      );
      expect(await mark.exists(), isFalse);
      expect(await cache.exists(), isFalse);
    });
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
      expect(r.artworkProgress?.gaps, continuation == 'restart' ? 1 : 0);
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
      '$platform Open Playlists after a slow return leaves artwork sync paused',
      (t) async {
        t.view.physicalSize = const Size(360, 740);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final b = _Bridge();
        final r = Remote(b);
        await t.pumpWidget(DapRemoteApp(remote: r));
        await t.pumpAndSettle();
        await r.covers.markArtwork(player, _receipt());
        r.accept(apple(frame: _frame('Playlists', 'before', [2, 3])));
        await t.pump();
        await t.tap(find.text('Library').last);
        await t.pumpAndSettle();
        final mark = r.artworkBookmark!;
        expect(r.thumbnail(r.libraryRows.first), variant(2));
        b.calls.clear();
        b.requests.clear();
        for (final status in [
          'Tap Library to reopen Apple Music. If it still won’t open, check the player for a prompt.',
          "The player's screen changed or did not settle. Refresh the library before retrying.",
        ]) {
          r.accept(apple()..['status'] = status);
          await t.pumpAndSettle();
          expect(find.text(status), findsNothing);
          expect(find.textContaining('Tap Open Playlists'), findsOneWidget);
          expect(find.text('Open Playlists').hitTestable(), findsOneWidget);
          expect(r.artworkPaused, isTrue);
          expect(r.artworkBookmark, same(mark));
          expect(b.requests, isEmpty);
        }
        await t.tap(find.text('Open Playlists'));
        await t.pump();
        r.accept(apple(frame: {'loading': true}));
        await t.pump(const Duration(seconds: 14));
        expect(find.text('Open Playlists'), findsNothing);
        // A delayed negotiated response skips new previews. Only identical
        // saved folders may reuse a picture. Never borrow one by position.
        r.accept(
          apple(frame: _frame('Playlists', 'after', [4, 2], gaps: {4, 2})),
        );
        await t.pumpAndSettle();
        expect(find.text('Track 4'), findsOneWidget);
        expect(r.thumbnail(r.libraryRows.first), isNull);
        expect(r.thumbnail(r.libraryRows.last), variant(2));
        expect(find.textContaining('Tap Open Playlists'), findsNothing);
        expect(r.artworkPaused, isTrue);
        expect(r.artworkBookmark, same(mark));
        expect(b.calls.single.$1, 'browse');
        expect(b.requests.single, {
          'section': 'Playlists',
          'knownCovers': contains(digest(variant(2)).substring(0, 16)),
        });
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
    for (final mode in ['paused', 'stop', 'changed header', 'first']) {
      testWidgets(
        '$platform single playlist action, $mode',
        (t) async {
          t.view.physicalSize = const Size(340, 730);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          final b = _Bridge();
          final r = Remote(b);
          await t.pumpWidget(DapRemoteApp(remote: r));
          await t.pumpAndSettle();
          if (mode != 'first') await r.covers.markArtwork(player, _receipt());
          r.accept(apple(frame: _frame('Playlists', 'before', [4])));
          final mark = r.artworkBookmark;
          if (mode != 'first') expect(mark?.index, 30);
          await t.pump();
          await t.tap(find.text('Library').last);
          await t.pumpAndSettle();
          await _visit(r, b);
          await t.pumpAndSettle();
          expect(find.text('Sync playlist artwork'), findsOneWidget);
          Future<void> press(String text) async {
            await t.ensureVisible(find.text(text).last);
            await t.pumpAndSettle();
            await t.tap(find.text(text).hitTestable().last);
            await t.pumpAndSettle();
          }

          await press('Sync playlist artwork');
          expect(find.text('Sync this playlist?'), findsOneWidget);
          expect(find.textContaining('wake the player'), findsOneWidget);
          expect(find.text('Start over'), findsNothing);
          await press('Cancel');
          expect(b.calls, isEmpty);
          await press('Sync playlist artwork');
          var step = 0;
          if (mode == 'stop') {
            await t.tap(find.text('Sync playlist').hitTestable().last);
            await t.pump();
            await t.pump(const Duration(milliseconds: 500));
            expect(r.syncingPlaylistArtwork, isTrue);
            expect(find.text('Stop').hitTestable(), findsOneWidget);
            expect(find.textContaining('Stage 4'), findsNothing);
            expect(find.text('This playlist only'), findsOneWidget);
            await t.tap(find.text('Stop').hitTestable());
            await t.pump();
            r.accept(apple(frame: _frame('Playlists', 'late', [4])));
            await t.pumpAndSettle();
            expect(r.syncingArtwork, isFalse);
            expect(b.requests, hasLength(1));
            expect(find.text('Playlist checked'), findsNothing);
          } else {
            b.reply = (q) {
              final frame = _playlistResponse(q, step++);
              if (mode == 'changed header' && q['section'] == 'Playlists') {
                frame['items'][1]['title'] = 'Other';
              }
              r.accept(apple(frame: frame));
            };
            await press('Sync playlist');
            final changed = mode == 'changed header';
            expect(
              find.text(changed ? 'Check interrupted' : 'Playlist checked'),
              findsOneWidget,
            );
            if (!changed) {
              expect(
                find.textContaining('3 of 3 song covers found.'),
                findsOneWidget,
              );
            }
            await press('Done');
            expect(step, changed ? 1 : 2);
          }
          expect(r.artworkBookmark, same(mark));
          if (mark != null) expect(find.text('Resume'), findsOneWidget);
          _readOnly(b);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }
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
