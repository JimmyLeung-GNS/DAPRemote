part of 'artwork_sync_test.dart';

void _artworkOverlapCases() {
  for (final example in [
    'outer left',
    'outer right',
    'adjacent repeat',
    'repeated left pair',
    'repeated right pair',
    'shared song twice in one view',
    'clipped return',
    'changed return',
    'unnumbered opening',
    'stopped return',
    'changed order on restart',
    'paired one',
    'paired two',
    'paired clipped left',
    'paired clipped right',
    'paired no opening',
    'paired edited neighbour',
    'paired stopped',
    'paired more copies',
    'paired next anchor repeated',
    'paired equal flanks',
    'paired right copy',
    'paired changed order on restart',
  ]) {
    test('Playlist with a repeated flank, $example', () async {
      final dir = await Directory.systemTemp.createTemp('repeated-flank-');
      addTearDown(() => dir.delete(recursive: true));
      // Row 15 repeats the song at 2. Its neighbouring window is
      // A B X A C (or A B X C B), split over two different pages.
      final identity = {
        8: 7,
        15: 2,
        if (example == 'outer right')
          17: 14
        else if (example == 'adjacent repeat')
          16: 17
        else
          16: 13,
        if (example == 'repeated left pair') 1: 14,
        if (example == 'repeated right pair') 3: 13,
        if (example == 'shared song twice in one view') 23: 2,
      };
      final paired = example.startsWith('paired');
      if (paired) {
        // Track A and B appear in the same order twice in the older
        // view. Only a return that spans all eight rows can prove it.
        identity
          ..clear()
          ..addAll({
            12: 1,
            13: 2,
            14: 1,
            15: 2,
            if (example == 'paired more copies') 8: 2,
            if (example == 'paired next anchor repeated') 16: 8,
            if (example == 'paired equal flanks') 17: 11,
            if (example == 'paired right copy') 20: 1,
          });
      }
      final reject = const {
        'paired more copies',
        'paired next anchor repeated',
        'paired equal flanks',
        'paired right copy',
        'adjacent repeat',
        'repeated left pair',
        'repeated right pair',
        'shared song twice in one view',
      }.contains(example);
      final confirms =
          example.startsWith('outer') ||
          example == 'paired one' ||
          example == 'paired two';
      final changedOrder = example.endsWith('changed order on restart');
      final saved = confirms || changedOrder;
      final changed =
          example == 'changed return' || example == 'paired edited neighbour';
      final stopped =
          example == 'stopped return' || example == 'paired stopped';
      final unnumbered =
          example == 'unnumbered opening' || example == 'paired no opening';
      final windows = [
        (0, 1, 5),
        (1, 5, 15),
        (2, example == 'paired two' ? 14 : 15, 27),
        (3, 27, 41),
        (
          2,
          example == 'clipped return' || example == 'paired clipped right'
              ? 15
              : 19,
          32,
        ),
        (
          1,
          example == 'paired clipped left' ? 11 : 7,
          example == 'clipped return' || example == 'paired clipped right'
              ? 16
              : 20,
        ),
        (0, 1, example == 'paired clipped left' ? 12 : 9),
      ];
      for (final cold in [false, true]) {
        final b = _Bridge(dir.path);
        final r = await _start(b);
        var step = 0, serial = 0;
        var observed = false;
        b.reply = (q) {
          if (q['section'] case final String section) {
            r.accept(
              apple(
                frame: _frame(section, 'dir-${serial++}', [
                  if (section == 'Playlists') 0,
                ]),
              ),
            );
            return;
          }
          final i = step++;
          final (page, first, last) = windows[i];
          final data = _frame(
            '',
            'win-$cold-$i',
            [for (int n = first; n <= last; n++) n],
            page: page,
            from: q['parent'] as String,
            playlist: 'Track 0',
            more: page != 3,
            gaps: cold || i < 4 ? {15, 22} : {},
          );
          if (i == 0) data.addAll(_image(92));
          for (final (offset, row) in (data['items'] as List<Json>).indexed) {
            final n = first + offset;
            final id = identity[n] ?? n;
            row['title'] = 'Track $id';
            row['rowKey'] = id.toRadixString(16).padLeft(32, '0');
            if (page != 0 || i == 6 && unnumbered) {
              row.remove('position');
            }
            if (!cold && i == 5 && n == 16 && changed ||
                cold && n == 37 && changedOrder) {
              row['subtitle'] = 'Different recording';
            }
          }
          if (i == 6 && !cold && stopped) {
            r.stopArtworkSync();
          }
          r.accept(apple(frame: data));
          if (i == 3) {
            observed = true;
            expect(r.libraryRows, hasLength(41));
            expect(r.thumbnail(r.libraryRows[14]), isNull);
            expect(
              r.thumbnail(r.libraryRows[21]),
              cold && confirms ? variant(22) : isNull,
            );
          }
        };
        final ok = await r.syncArtwork(r.artworkGesture);
        await r.covers.settled;
        _readOnly(b);
        expect(observed, isTrue);
        if (!cold) {
          expect(ok, !stopped && !changed);
          if (reject) {
            expect(step, 4);
          } else if (!changed) {
            expect(step, 7);
          }
          if (ok) expect(r.artworkProgress?.gaps, saved ? 1 : 2);
        }
      }
    });
  }
}
