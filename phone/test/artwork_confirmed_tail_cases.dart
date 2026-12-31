part of 'artwork_sync_test.dart';

// A final unnumbered window may start on a repeated song or contain
// a repeated group. Only verified unique rows can bind it to the
// preceding display. No picture from a repeated row may be adopted.
void _confirmedTailCases() {
  for (final shape in ['pair', 'scattered', 'outer', 'dense', 'middle']) {
    for (final issue in [
      'match',
      'split',
      'no new image',
      'conflict',
      'no bytes',
      'one match',
      'same art',
      'adjacent only',
      'weak start',
      'wrong epoch',
      'stale previous',
      'old row',
      'changed row',
      'reordered',
      'track number',
      'bad opening',
      'unproved join',
      'wrong parent',
      'earlier request',
      'extra action',
      'same last row',
      'reused revision',
      'stopped',
    ]) {
      // Use one representative shape for protocol and lifecycle faults.
      if (shape != 'pair' &&
          !const {
            'match',
            'no new image',
            'split',
            'conflict',
            'same art',
            'same last row',
          }.contains(issue)) {
        continue;
      }
      test('Corroborated playlist ending, $shape, $issue', () async {
        final b = _Bridge();
        final r = await _start(b);
        final ok = const ['match', 'split', 'no new image'].contains(issue);
        final count = shape == 'dense'
            ? 45
            : shape == 'pair'
            ? 55
            : 43;
        final ends = [5, 19, 32, if (count > 45) 45, count];
        final repeated = switch (shape) {
          'pair' => {51: 49, 52: 50},
          'scattered' => {32: 1, 37: 34, 40: 33, 41: 35},
          'dense' => {
            25: 19,
            32: 26,
            33: 22,
            35: 19,
            37: 13,
            38: 17,
            40: 15,
            41: 16,
            42: 12,
            43: 20,
          },
          'outer' => {35: 8, 36: 9, 41: 10, 42: 11},
          _ => {35: 14, 37: 11, 38: 12},
        };
        if (issue == 'same last row') repeated[count] = 16;
        final first = count - 8;
        final unique = [
          for (int n = first; n < count; n++)
            if (!repeated.containsKey(n) && !repeated.containsValue(n)) n,
        ];
        final gap = issue == 'same last row' ? unique.last : count;
        var step = 0, rev = 0;
        b.reply = (q) {
          if (q['section'] case final String section) {
            r.accept(
              apple(
                frame: _frame(section, 'sec${rev++}', [
                  if (section == 'Playlists') 0,
                ]),
              ),
            );
            return;
          }
          final page = step++;
          final last = page == ends.length;
          final start = last
              ? first
              : page == 0
              ? 1
              : ends[page - 1];
          final end = last ? count : ends[page];
          final data = _frame(
            '',
            'frame$page',
            [for (var n = start; n <= end; n++) n],
            page: page,
            from: q['parent'] as String,
            more: !last,
            playlist: 'Track 0',
            gaps: {if (!last || issue == 'no new image') gap},
          );
          if (page == 0) data.addAll(_image(808));
          final rows = data['items'] as List<Json>;
          for (final row in rows) {
            final n = row['position'] as int;
            final id = repeated[n] ?? n;
            if (page > 0 || issue == 'bad opening') row.remove('position');
            row['title'] = 'Track $id';
            row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
            if (issue == 'unproved join' && n == 8) row['subtitle'] = '';
            if (last &&
                (repeated.containsKey(n) || repeated.containsValue(n))) {
              row.addAll(_image(400 + n));
            }
            if (issue == 'same art' && unique.contains(n)) {
              row.addAll(_image(577));
            }
            if (last &&
                (issue == 'adjacent only' && n > first + 1 ||
                    issue == 'weak start' && n < first + 3)) {
              row.remove('thumbKey');
              row.remove('thumb');
            }
            if (issue == 'no bytes' && unique.contains(n)) row.remove('thumb');
            if (last &&
                issue == 'one match' &&
                unique.contains(n) &&
                n != unique.first) {
              row.remove('thumbKey');
              row.remove('thumb');
            }
          }
          if (last) {
            switch (issue) {
              case 'conflict':
                rows[unique.first - first].addAll(_image(710));
              case 'wrong epoch':
                data['scopeEpoch'] = 'stale';
              case 'old row':
                rows.first['id'] = 'ui:frame1:11';
              case 'changed row':
                rows[3]['title'] = 'Alternate recording';
              case 'reordered':
                rows.insert(2, rows.removeAt(3));
              case 'track number':
                rows[2]['trackNumber'] = 7;
              case 'stale previous':
                data['previousId'] = 'ui:frame1:previous';
              case 'wrong parent':
                data['requestedParent'] = 'ui:wrong';
              case 'earlier request':
                data['applePlaylistReturn'] = true;
              case 'extra action':
                data['playlistPlayId'] = 'ui:play';
              case 'reused revision':
                data['revision'] = 'frame1';
              case 'stopped':
                r.stopArtworkSync();
              case 'split':
                rows.last.remove('thumb');
            }
          }
          r.accept(apple(frame: data));
          if (last && issue == 'split') {
            expect(r.thumbnail(r.libraryRows.last), isNull);
            rows.last.addAll(_image(count));
            r.accept(apple(frame: data));
          }
          if (last && ok) {
            expect(r.libraryRows, hasLength(count));
            for (int n = first; n <= count; ++n) {
              expect(r.covers.lookup(player, digest(variant(400 + n))), isNull);
              expect(
                r.thumbnail(r.libraryRows[n - 1]),
                issue == 'no new image' && n == count ? isNull : variant(n),
                reason: 'row $n',
              );
            }
          }
        };
        expect(await r.syncArtwork(r.artworkGesture), ok);
        _readOnly(b);
        expect(step, ends.length + 1);
        if (issue != 'stopped') {
          expect(r.artworkProgress?.total, 1 + count);
          if (ok) {
            expect(r.artworkProgress?.gaps, issue == 'no new image' ? 1 : 0);
          }
        }
      });
    }
  }
  // A repeat at the very end rules out a single unique trailing
  // anchor. Three separate matching pictures and an unambiguous
  // sequence of pairs can prove a view, never a repeated picture.
  for (final long in [false, true]) {
    for (final issue in [
      'pictured',
      'no new art',
      'missing last reference',
      'conflicting repeat',
      'all same picture',
      'just two photos',
      'one changed key',
      'wrong neighbour',
      'repeated pair',
      'same title three times',
      'no unique anchor',
      'stale position',
      'unverified hashes',
      'indistinguishable editions',
      'only one matching area',
      'old control',
      'short suffix',
    ]) {
      test(
        'Repeated trailing credit with independent pictures, $long, $issue',
        () async {
          final b = _Bridge();
          final r = await _start(b);
          final expected = const {
            'pictured',
            'no new art',
            'missing last reference',
          }.contains(issue);
          final ends = long ? [5, 18, 32, 45, 58, 71] : [5, 14];
          final count = ends.last;
          final first = count - (issue == 'short suffix' ? 5 : 8);
          final repeats = long
              ? <int, int>{
                  52: 37,
                  53: 33,
                  56: 29,
                  58: 34,
                  59: 35,
                  60: 36,
                  61: 26,
                  62: 31,
                  63: 22,
                  65: 47,
                  66: 49,
                  67: 46,
                  68: 39,
                  69: 51,
                  70: issue == 'repeated pair' ? 27 : 38,
                  71: issue == 'repeated pair' ? 28 : 40,
                  if (issue == 'same title three times') 55: 40,
                  if (issue == 'no unique anchor') 64: 16,
                }
              : <int, int>{
                  12: 8,
                  13: issue == 'repeated pair' ? 3 : 7,
                  14: 4,
                  if (issue == 'same title three times') 6: 4,
                  if (issue == 'no unique anchor') ...{
                    6: 1,
                    9: 2,
                    10: 3,
                    11: 5,
                  },
                };
          final gap = issue == 'short suffix'
              ? count - 2
              : long
              ? 64
              : 10;
          var step = 0, rev = 0;
          b.reply = (q) {
            if (q['section'] case final String name) {
              r.accept(
                apple(
                  frame: _frame(name, 'grid${rev++}', [
                    if (name == 'Playlists') 0,
                  ]),
                ),
              );
              return;
            }
            final i = step++;
            final tail = i == ends.length;
            final lower = tail
                ? first
                : i == 0
                ? 1
                : ends[i - 1];
            final upper = tail ? count : ends[i];
            final data = _frame(
              '',
              'scoped$i',
              [for (int n = lower; n <= upper; n++) n],
              from: q['parent'] as String,
              page: i,
              more: !tail,
              playlist: 'Track 0',
              gaps: {
                if (!tail || issue == 'no new art') gap,
                if (!tail || issue == 'missing last reference') count,
              },
            );
            if (i == 0) data.addAll(_image(710));
            final rows = data['items'] as List<Json>;
            for (final row in rows) {
              final n = row['position'] as int;
              final id = repeats[n] ?? n;
              if (i != 0) row.remove('position');
              row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
              row['title'] = 'Track $id';
              if (issue == 'indistinguishable editions' &&
                  n != count &&
                  n != gap &&
                  repeats.containsKey(n)) {
                row.addAll(_image(id));
              }
              if (tail &&
                  issue == 'only one matching area' &&
                  n > first + 2 &&
                  n != gap) {
                row.remove('thumb');
                row.remove('thumbKey');
              }
              if (issue == 'all same picture' &&
                  n >= first &&
                  n != gap &&
                  n != count) {
                row.addAll(_image(909));
              }
              if (issue == 'unverified hashes' &&
                  n >= first &&
                  n != gap &&
                  n != count) {
                row.remove('thumb');
              }
              if (tail &&
                  issue == 'just two photos' &&
                  n != first &&
                  n != count - 2 &&
                  n != count &&
                  n != gap) {
                row.remove('thumb');
                row.remove('thumbKey');
              }
            }
            if (tail) {
              switch (issue) {
                case 'conflicting repeat':
                  rows[rows.length - 2].addAll(_image(808));
                case 'one changed key':
                  rows[2]['rowKey'] = 'f' * 32;
                case 'wrong neighbour':
                  rows[1]['subtitle'] = 'Different';
                case 'old control':
                  rows.last['id'] = 'ui:scoped0:1';
                case 'stale position':
                  rows.last['position'] = count;
              }
            }
            r.accept(apple(frame: data));
            if (tail && expected) {
              expect(r.libraryRows, hasLength(count));
              expect(r.thumbnail(r.libraryRows.last), isNull);
              expect(r.covers.lookup(player, digest(variant(count))), isNull);
              expect(
                r.thumbnail(r.libraryRows[gap - 1]),
                issue == 'no new art' ? isNull : variant(gap),
              );
            }
          };
          final ok = await r.syncArtwork(r.artworkGesture);
          _readOnly(b);
          expect(ok, expected);
          expect(step, ends.length + 1);
          expect(r.artworkProgress?.total, count + 1);
          expect(
            r.artworkProgress?.gaps,
            issue == 'unverified hashes'
                ? 9
                : expected && issue != 'no new art'
                ? 1
                : 2,
          );
        },
      );
    }
  }
  for (final scenario in [
    'one more',
    'two more',
    'overlap one repeated',
    'overlap two repeated',
    'same repeated',
    'shorter repeated',
    'different start',
    'different end',
    'unrelated',
    'overlap adds songs',
  ]) {
    test('Longer final playlist viewport, $scenario', () async {
      final b = _Bridge();
      final r = await _start(b);
      var rev = 0, step = 0;
      b.reply = (q) {
        if (q['section'] case final String section) {
          r.accept(
            apple(
              frame: _frame(section, 'grid${rev++}', [
                if (section == 'Playlists') 0,
              ]),
            ),
          );
          return;
        }
        final page = step++;
        final (from, to) = [
          (1, 5),
          (5, 18),
          (18, 32),
          (32, 40),
          switch (scenario) {
            'two more' => (30, 40),
            'same repeated' => (32, 40),
            'shorter repeated' => (33, 40),
            'unrelated' => (41, 50),
            'overlap adds songs' => (39, 48),
            _ => (31, 40),
          },
        ][page];
        final data = _frame(
          '',
          'p$page',
          [for (int n = from; n <= to; n++) n],
          from: q['parent'] as String,
          page: page,
          more: page < 4,
          playlist: 'Track 0',
        );
        if (page == 0) data.addAll(_image(710));
        final rows = data['items'] as List<Json>;
        if (page != 0) {
          for (final row in rows) {
            final n = row.remove('position') as int;
            final repeat = switch (scenario) {
              'overlap one repeated' when n == 40 => 31,
              'overlap two repeated' when n >= 39 => n - 8,
              'same repeated' when n == 40 => 32,
              'shorter repeated' when n == 40 => 33,
              _ => n,
            };
            row['title'] = 'Track $repeat';
            row['rowKey'] = repeat.toRadixString(16).padLeft(32, '0');
          }
        }
        if (page == 4) {
          if (scenario == 'different start') rows.first['subtitle'] = 'Changed';
          if (scenario == 'different end') rows.last['title'] = 'Changed';
        }
        r.accept(apple(frame: data));
      };
      final valid = scenario == 'unrelated' || scenario == 'overlap adds songs';
      expect(await r.syncArtwork(r.artworkGesture), valid);
      _readOnly(b);
      expect(
        r.artworkProgress?.total,
        valid
            ? scenario == 'unrelated'
                  ? 51
                  : 49
            : 41,
      );
    });
  }
  for (final variantName in [
    'same',
    'earlier edit',
    'new cover',
    'wrong player',
    'unverified image',
    'delayed cover',
  ]) {
    test('Offline revisit of a pictured ending, $variantName', () async {
      final dir = await Directory.systemTemp.createTemp('offline-revisit-');
      addTearDown(() => dir.delete(recursive: true));
      for (final cold in [false, true]) {
        final b = _Bridge(dir.path), r = await _start(b);
        final opening = _frame('Playlists', 'grid', [1]);
        final from = apple(frame: opening);
        if (cold && variantName == 'wrong player') {
          from['connectionSetup']['coverScope'] = other;
        }
        r.accept(from);
        await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
        b.calls.clear();
        const windows = [
          (1, 5),
          (5, 19),
          (19, 32),
          (32, 45),
          (45, 55),
          (47, 55),
        ];
        Object? old;
        for (final (i, window) in windows.indexed) {
          final last = i == windows.length - 1;
          final frame = _frame(
            '',
            'view$i',
            [for (int n = window.$1; n <= window.$2; n++) n],
            page: i,
            from: i == 0 ? 'ui:grid:1' : r.library['parent'] as String,
            more: !last,
            playlist: 'Track 1',
            gaps: {if (!last || cold || variantName == 'unverified image') 55},
          );
          if (i == 0) frame.addAll(_image(350));
          final rows = frame['items'] as List<Json>;
          for (final row in rows) {
            final n = row['position'] as int;
            if (i != 0) row.remove('position');
            if (n == 51 || n == 52) {
              row['title'] = 'Track ${n - 2}';
              row['rowKey'] = (n - 2).toRadixString(16).padLeft(32, '0');
            }
            if (last && n >= 49 && n <= 52) row.addAll(_image(n + 500));
            if (cold && n == 12 && variantName == 'earlier edit') {
              row['rowKey'] = 'f' * 32;
            }
          }
          if (last && !cold && variantName == 'unverified image') {
            rows.last['thumbKey'] = 'c' * 64;
          }
          if (last && cold && variantName == 'new cover') {
            rows.last.addAll(_image(311));
          }
          if (last && !cold && variantName == 'delayed cover') {
            rows.last.remove('thumb');
          }
          final message = apple(frame: frame);
          if (cold && variantName == 'wrong player') {
            message['connectionSetup']['coverScope'] = other;
          }
          if (i == 0) {
            r.accept(message);
            await r.covers.settled;
            b.calls.clear();
            continue;
          }
          if (last) old = r.listIdentity;
          r.userScrolled(1);
          final next = r.extendLibrary();
          await _tick();
          expect(b.calls.last.$1, 'browse');
          r.accept(message);
          if (last && !cold && variantName == 'delayed cover') {
            expect(r.thumbnail(r.libraryRows.last), isNull);
            rows.last.addAll(_image(55));
            r.accept(apple(frame: frame));
          }
          await next;
          expect(r.libraryInvalidated, isFalse);
          expect(r.libraryRows.length, window.$2);
          if (last) {
            expect(r.listIdentity, isNot(same(old)));
            for (int n = 49; n <= 52; n++) {
              expect(r.thumbnail(r.libraryRows[n - 1]), variant(n));
              expect(r.covers.lookup(player, digest(variant(n + 500))), isNull);
            }
            expect(
              r.thumbnail(r.libraryRows.last),
              variantName == 'unverified image' ||
                      cold &&
                          (variantName == 'earlier edit' ||
                              variantName == 'wrong player')
                  ? isNull
                  : variant(cold && variantName == 'new cover' ? 311 : 55),
            );
            b.calls.clear();
            await r.activateRow(old!, 54, r.libraryRows.last);
            await r.playItem(
              rows.last,
              revision: frame['revision'] as String,
              sourceScope: r.scope,
            );
            expect(b.calls, isEmpty);
          }
        }
        await r.covers.settled;
      }
    });
  }
}
