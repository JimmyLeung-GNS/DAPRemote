part of 'artwork_sync_test.dart';

// Three forward windows. The mini player can move the last return
// boundary to just after the opening. Only that same numbered page
// can close the walk. Do not join arbitrary adjacent lists.
void _numberedReturnCases() {
  for (final kind in [
    'identical',
    'split pictures',
    'still clipped',
    'one anchor',
    'same picture',
    'missing bytes',
    'conflicting cover',
    'missing number',
    'shifted positions',
    'unverified opening',
    'different recording',
    'new track number',
    'moved rows',
    'renamed first',
    'repeated titles',
    'wrong collection',
    'wrong source',
    'wrong generation',
    'reused revision',
    'reused control',
    'previous remains',
    'stale page',
    'song search',
    'extra action',
    'incomplete',
    'skipped one',
    'no earlier return',
    'cancelled',
  ]) {
    test('Adjacent numbered playlist opening, $kind', () async {
      final valid = const {
        'identical',
        'split pictures',
        'still clipped',
      }.contains(kind);
      final dir = valid
          ? await Directory.systemTemp.createTemp('numbered-return-')
          : null;
      if (dir != null) addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir?.path);
      final r = await _start(b);
      var serial = 0, step = 0;
      final short = kind == 'no earlier return';
      final pages = <(int, int, int)>[
        (0, 1, 5),
        (1, short ? 6 : 5, 19),
        if (!short) ...[(2, 18, 26), (1, kind == 'skipped one' ? 7 : 6, 19)],
        (0, 1, kind == 'incomplete' ? 4 : 5),
      ];
      b.reply = (q) {
        if (q['section'] case final String section) {
          r.accept(
            apple(
              frame: _frame(section, 'folders${serial++}', [
                if (section == 'Playlists') 0,
              ]),
            ),
          );
          return;
        }
        final index = step++;
        final (page, from, to) = pages[index];
        final finalRead = index == pages.length - 1;
        final numbered = page == 0;
        final data = _frame(
          '',
          'adj$index',
          [for (int n = from; n <= to; n++) n],
          from: q['parent'] as String,
          page: page,
          playlist: 'Track 0',
          more: index != (short ? 1 : 2),
          gaps: {
            if (!finalRead || kind == 'still clipped') ...[3, 4, 5],
            16,
            17,
            18,
          },
        );
        if (index == 0) data.addAll(_image(112));
        final rows = data['items'] as List<Json>;
        for (final row in rows) {
          final n = row['position'] as int;
          if (!numbered || index == 0 && kind == 'unverified opening') {
            row.remove('position');
          }
          if (kind == 'repeated titles' && n == 10) {
            row['rowKey'] = '2'.padLeft(32, '0');
            row['title'] = 'Track 2';
          }
          if (n == 2 && kind == 'same picture') row.addAll(_image(1));
          if (n <= 2 && kind == 'missing bytes') row.remove('thumb');
        }
        if (finalRead) {
          switch (kind) {
            case 'split pictures':
              rows.last.remove('thumb');
            case 'one anchor':
              rows[1].remove('thumbKey');
              rows[1].remove('thumb');
            case 'conflicting cover':
              rows[1].addAll(_image(800));
            case 'missing number':
              rows.last.remove('position');
            case 'shifted positions':
              for (final row in rows) {
                row['position'] = (row['position'] as int) + 1;
              }
            case 'different recording':
              rows.last['rowKey'] = 'e' * 32;
            case 'new track number':
              rows.last['trackNumber'] = 5;
            case 'moved rows':
              final a = rows[3], b = rows[4];
              rows[3] = {...b, 'position': 4};
              rows[4] = {...a, 'position': 5};
            case 'renamed first':
              rows.first['title'] = 'Reissue';
            case 'wrong collection':
              data['collectionId'] = 'another';
            case 'wrong source':
              data['scopeSource'] = Remote.mango;
            case 'wrong generation':
              data['scopeEpoch'] = 'later';
            case 'reused revision':
              data['revision'] = 'adj0';
            case 'reused control':
              rows.last['id'] = 'ui:adj1:12';
            case 'previous remains':
              data['previousId'] = 'ui:more';
            case 'stale page':
              data['viewRevision'] = 'adj0';
            case 'song search':
              data['appleSongSearch'] = true;
            case 'extra action':
              data['playlistPlayId'] = 'ui:play';
            case 'cancelled':
              r.stopArtworkSync();
          }
        }
        r.accept(apple(frame: data));
        if (finalRead && kind == 'split pictures') {
          rows.last.addAll(_image(5));
          r.accept(apple(frame: data));
        }
      };
      final ok = await r.syncArtwork(r.artworkGesture);
      await r.covers.settled;
      expect(ok, valid);
      _readOnly(b);
      expect(step, pages.length);
      if (!short && kind != 'cancelled') {
        expect(r.artworkProgress?.total, 27);
        expect(
          r.artworkProgress?.gaps,
          valid && kind != 'still clipped'
              ? 3
              : kind == 'missing bytes'
              ? 8
              : 6,
        );
      }
      if (!valid) return;
      final cold = await _start(_Bridge(dir!.path));
      final opening = _frame('Playlists', 'cold', [0]);
      cold.accept(apple(frame: opening));
      await cold.activateRow(cold.listIdentity!, 0, cold.libraryRows.first);
      final detail = _frame(
        '',
        'return1',
        [1, 2, 3, 4, 5],
        from: 'ui:cold:0',
        playlist: 'Track 0',
        more: true,
        gaps: {3, 4, 5},
      )..addAll(_image(112));
      cold.accept(apple(frame: detail));
      await cold.covers.settled;
      for (int n = 3; n <= 5; n++) {
        expect(
          cold.thumbnail(cold.libraryRows[n - 1]),
          kind == 'still clipped' ? isNull : variant(n),
        );
      }
    });
  }
}
