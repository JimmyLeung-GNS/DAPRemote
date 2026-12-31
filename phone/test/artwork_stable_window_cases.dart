part of 'artwork_sync_test.dart';

void _sameLastViewCases() {
  // The 40- and 80-row observations ended with eight new rows. Model
  // a one-row overlap and the mini player moving away from the last
  // nine rows. The extra scroll adds no track and has no live actions.
  for (final scenario in [
    'unchanged',
    'repeated interiors',
    'no new picture',
    'moved rows',
    'changed first hash',
    'duplicate control',
    'stale visible revision',
    'different final source',
    'split images',
    'changed lead',
    'changed middle',
    'changed last',
    'edited number',
    'different album',
    'disabled',
    'empty artist',
    'opening control',
    'earlier row control',
    'reused page',
    'blank revision',
    'last repeated',
    'leading repeat',
    'interior duplicate',
    'numbered row',
    'no opening numbers',
    'search',
    'extra command',
    'other generation',
    'other parent',
    'no previous',
    'short ambiguous view',
    'unverified prefix',
    'stopped',
  ]) {
    test('Same final playlist window, $scenario', () async {
      final b = _Bridge();
      final r = await _start(b);
      final dense = scenario == 'repeated interiors';
      final short = scenario == 'short ambiguous view';
      final ends = [
        5,
        18,
        32,
        if (dense) ...[45, 58, 72],
        dense
            ? 80
            : short
            ? 34
            : 40,
      ];
      final count = ends.last;
      final expected = [
        'unchanged',
        'repeated interiors',
        'no new picture',
        'split images',
      ].contains(scenario);
      final first = ends[ends.length - 2];
      final repeat = <int, int>{
        if (dense) ...{
          33: 10,
          35: 2,
          36: 5,
          37: 6,
          40: 7,
          41: 28,
          42: 21,
          43: 30,
          44: 25,
          45: 29,
          46: 27,
          55: 17,
          58: 12,
          61: 7,
          62: 2,
          63: 9,
          64: 16,
          65: 6,
          66: 3,
          67: 4,
          68: 5,
          70: 10,
          73: 71,
          76: 20,
          78: 19,
          79: 18,
        },
        if (scenario == 'last repeated') count: 22,
        if (scenario == 'leading repeat') first: 4,
        if (scenario == 'interior duplicate') first + 4: first + 2,
      };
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
        final page = step++;
        final tail = page == ends.length;
        final index = tail ? page - 1 : page;
        final from = index == 0 ? 1 : ends[index - 1];
        final to = ends[index];
        final data = _frame(
          '',
          'end$page',
          [for (int n = from; n <= to; n++) n],
          from: request['parent'] as String,
          page: page,
          more: !tail,
          playlist: 'Track 0',
          gaps: {if (!tail || scenario == 'no new picture') count},
        );
        if (page == 0) data.addAll(_image(94));
        final rows = data['items'] as List<Json>;
        for (final row in rows) {
          final n = row['position'] as int;
          if (page > 0 || scenario == 'no opening numbers') {
            row.remove('position');
          }
          if (scenario == 'unverified prefix' && n == 10) row['subtitle'] = '';
          if (repeat[n] case final int id) {
            row['title'] = 'Track $id';
            row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
            if (tail) row.addAll(_image(n + 500));
          }
        }
        if (tail) {
          switch (scenario) {
            case 'changed lead':
              rows.first['title'] = 'Different record';
            case 'changed middle':
              rows[3]['rowKey'] = 'c' * 32;
            case 'changed last':
              rows.last['subtitle'] = 'Someone else';
            case 'moved rows':
              rows.insert(3, rows.removeAt(1));
            case 'changed first hash':
              rows.first['rowKey'] = 'b' * 32;
            case 'duplicate control':
              rows[2]['id'] = data['previousId'];
            case 'stale visible revision':
              data['viewRevision'] = 'end2';
            case 'different final source':
              data['scopeSource'] = Remote.mango;
            case 'split images':
              rows.last.remove('thumb');
            case 'edited number':
              rows.last['trackNumber'] = 2;
            case 'different album':
              data['collectionId'] = 'different';
            case 'disabled':
              rows[4]['playable'] = false;
            case 'empty artist':
              rows[1]['subtitle'] = '';
            case 'opening control':
              data['backId'] = 'ui:end0:scroll';
            case 'earlier row control':
              rows[2]['id'] = 'ui:end1:5';
            case 'blank revision':
              data['revision'] = ' ';
            case 'reused page':
              data['revision'] = 'end1';
            case 'numbered row':
              rows.first['position'] = first;
            case 'search':
              data['appleSongSearch'] = true;
            case 'extra command':
              data['playlistShuffleId'] = 'ui:invalid';
            case 'other generation':
              data['scopeEpoch'] = 'old';
            case 'other parent':
              data['requestedParent'] = 'ui:bad';
            case 'no previous':
              data.remove('previousId');
            case 'stopped':
              r.stopArtworkSync();
          }
        }
        r.accept(apple(frame: data));
        if (tail && scenario == 'split images') {
          expect(r.thumbnail(r.libraryRows.last), isNull);
          rows.last.addAll(_image(count));
          r.accept(apple(frame: data));
        }
        if (tail && expected) {
          expect(r.libraryRows, hasLength(count));
          expect(
            r.thumbnail(r.libraryRows.last),
            scenario == 'no new picture' ? isNull : variant(count),
          );
          for (final n in repeat.keys) {
            expect(r.thumbnail(r.libraryRows[n - 1]), variant(n));
            expect(r.covers.lookup(player, digest(variant(n + 500))), isNull);
          }
        }
      };
      final ok = await r.syncArtwork(r.artworkGesture);
      _readOnly(b);
      expect(step, ends.length + 1);
      expect(ok, expected);
      if (scenario != 'stopped') {
        expect(r.artworkProgress?.total, 1 + count);
        expect(
          r.artworkProgress?.gaps,
          expected && scenario != 'no new picture' ? 0 : 1,
        );
      }
    });
  }

  for (final mode in [
    'same',
    'suffix',
    'split',
    'changed order',
    'missing bytes',
    'previous JPEG',
  ]) {
    test('Same final playlist window and cold browse, $mode', () async {
      final dir = await Directory.systemTemp.createTemp('same-window-art-');
      addTearDown(() => dir.delete(recursive: true));
      for (final cold in [false, true]) {
        final bridge = _Bridge(dir.path);
        final remote = await _start(bridge);
        final intro = _frame('Playlists', 'grid', [1]);
        remote.accept(apple(frame: intro));
        await remote.activateRow(
          remote.listIdentity!,
          0,
          remote.libraryRows.first,
        );
        final first = _frame(
          '',
          'start',
          [1, 2, 3, 4, 5],
          from: 'ui:grid:1',
          more: true,
          playlist: 'Track 1',
        )..addAll(_image(60));
        remote.accept(apple(frame: first));
        await remote.covers.settled;
        bridge.calls.clear();
        final windows = [
          (5, 18),
          (18, 32),
          (32, 40),
          (mode == 'suffix' ? 34 : 32, 40),
        ];
        Object? old;
        for (final (i, window) in windows.indexed) {
          final last = i == 3;
          final expectedParent = remote.library['parent'];
          if (last) old = remote.listIdentity;
          final frame = _frame(
            '',
            'window$i',
            [for (int n = window.$1; n <= window.$2; n++) n],
            from: expectedParent as String,
            page: i + 1,
            more: !last,
            gaps: {if (cold || !last) 40},
            playlist: 'Track 1',
          );
          final rows = frame['items'] as List<Json>;
          if (last && !cold && (mode == 'split' || mode == 'missing bytes')) {
            rows.last.remove('thumb');
          }
          if (!cold && i == 2 && mode == 'previous JPEG') {
            rows.last.addAll(_image(270));
          }
          if (cold && i == 1 && mode == 'changed order') {
            rows[6]['subtitle'] = 'New release';
          }

          for (final item in frame['items'] as List<Json>) {
            item.remove('position');
          }
          remote.userScrolled(1);
          final next = remote.extendLibrary();
          await _tick();
          expect(bridge.calls.last.$1, 'browse');
          expect(bridge.calls.last.$2['parent'], expectedParent);
          remote.accept(apple(frame: frame));
          await next;
          expect(remote.libraryInvalidated, isFalse);
          expect(remote.libraryRows.length, window.$2);
          expect(remote.listHasMore, !last);
          if (last) {
            if (mode == 'split' && !cold) {
              expect(remote.thumbnail(remote.libraryRows.last), isNull);
              rows.last.addAll(_image(40));
              remote.accept(apple(frame: frame));
            }
            expect(remote.listIdentity, isNot(same(old)));
            final missing =
                mode == 'missing bytes' || (cold && mode == 'changed order');
            expect(
              remote.thumbnail(remote.libraryRows.last),
              missing ? isNull : variant(40),
              reason: 'cold=$cold',
            );
            bridge.calls.clear();
            await remote.activateRow(old!, 39, remote.libraryRows.last);
            await remote.playItem(
              frame['items'].last as Json,
              revision: 'window3',
              sourceScope: remote.scope,
            );
            expect(bridge.calls, isEmpty);
          }
        }
        await remote.covers.settled;
      }
    });
  }
}
