part of 'artwork_sync_test.dart';

// Shared fixtures exercise the real Remote and cover store on both phone layouts.
void _artworkRetryCases() {
  test(
    'Deferred results survive all receipt slots and cannot grant a retry',
    () async {
      final dir = await Directory.systemTemp.createTemp('receipt-max-');
      addTearDown(() => dir.delete(recursive: true));
      final store = CoverStore(() async => dir.path);
      await store.start();
      final players = [for (final s in '12345678'.split('')) s * 32];
      const numbers = [1, 7, 8, 9, 91, 9999, 10000];
      for (final scope in players) {
        final finished = scope != players.first;
        expect(
          await store.markArtwork(
            scope,
            ArtworkBookmark(
              stage: finished ? ArtworkStage.artists : ArtworkStage.tracks,
              order: 'a' * 64,
              index: finished ? 0 : 10000,
              skipped: 8,
              songsDigest: finished ? '' : 'b' * 64,
              deferred: numbers,
              finished: finished,
              checked: 12366,
              missing: 1769,
            ),
          ),
          isTrue,
        );
      }
      final file = File.fromUri(dir.uri.resolve('artwork-progress-v1.json'));
      expect(await file.length(), lessThan(20480));
      final restored = CoverStore(() async => dir.path);
      await restored.start();
      for (final scope in players) {
        final finished = scope != players.first;
        expect(restored.artworkBookmark(scope) == null, finished);
        expect(restored.lastArtworkResult(scope) == null, !finished);
        final mark =
            restored.artworkBookmark(scope) ??
            restored.lastArtworkResult(scope)!;
        expect(mark.songsDigest, finished ? '' : 'b' * 64);
        expect(mark.deferred, numbers);
        expect(mark.skipped, 8);
        expect(mark.deferred.clear, throwsUnsupportedError);
      }
      final before = await file.readAsString();
      final valid = restored.lastArtworkResult(players.last);
      for (final bad in <List<int>>[
        [],
        [0],
        [-1],
        [10001],
        [13, 13],
        [15, 3],
        [2, 3, 4],
      ]) {
        expect(
          await restored.markArtwork(
            players.last,
            ArtworkBookmark(
              stage: ArtworkStage.artists,
              order: 'a' * 64,
              finished: true,
              skipped: 2,
              deferred: bad,
            ),
          ),
          isFalse,
        );
      }
      expect(restored.lastArtworkResult(players.last), same(valid));
      expect(await file.readAsString(), before);
      final records = jsonDecode(before) as Map;
      final key = records.keys.first;
      final row = records[key][0] as List;
      // Even a well-checksummed malformed item stays isolated.
      row.last = [false, '%%%'];
      records[key][1] = digest(utf8.encode(jsonEncode([key, ...row])));
      await file.writeAsString(jsonEncode(records));
      final clean = CoverStore(() async => dir.path);
      await clean.start();
      expect(clean.artworkBookmark(players.first), isNull);
      expect(clean.lastArtworkResult(players.first), isNull);
      expect(clean.lastArtworkResult(players.last)?.deferred, numbers);
      await clean.clear();
      expect(await file.exists(), isFalse);
    },
  );

  for (final mode in [
    'Resume',
    'Start over',
    'Stop',
    'no automatic reads',
    'failed disk write',
  ]) {
    test('Deferred receipt, $mode', () async {
      final dir = await Directory.systemTemp.createTemp('receipt-restart-');
      addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir.path);
      final r = await _start(b);
      final playlists = _frame('Playlists', 'origin', [0, 1, 2]);
      final order = digest(
        utf8.encode(
          jsonEncode([
            for (final item in objects(playlists['items']))
              [
                item['position'],
                item['rowKey'],
                item['title'],
                item['subtitle'],
              ],
          ]),
        ),
      );
      final saved = ArtworkBookmark(
        stage: ArtworkStage.tracks,
        order: order,
        index: 2,
        checked: 10,
        missing: 2,
        skipped: 1,
        deferred: const [2],
      );
      expect(await r.covers.markArtwork(player, saved), isTrue);
      final b2 = _Bridge(dir.path);
      final next = await _start(b2);
      await next.covers.start();
      expect(next.artworkProgress?.deferred, [2]);
      expect(next.pausedArtworkPlaylist, 3);
      expect(b2.requests, isEmpty);
      expect(
        await next.syncArtwork(
          next.artworkGesture,
          skipPlaylist: 3,
          retryPlaylists: true,
        ),
        isFalse,
      );
      expect(b2.requests, isEmpty);
      if (mode == 'no automatic reads') {
        next.setForeground(false);
        next.setForeground(true);
        await _tick();
        expect(b2.requests, isEmpty);
        return;
      }
      final visits = <int>[];
      var rev = 0;
      b2.reply = (q) {
        final id = 'tt${++rev}';
        if (q['section'] case final String section) {
          final data = _frame(section, id, [
            if (section == 'Playlists') ...[0, 1, 2],
          ]);
          if (mode == 'Stop') next.stopArtworkSync();
          if (mode == 'failed disk write' && section == 'Artists') {
            Directory.fromUri(
              dir.uri.resolve('artwork-progress-v1.json.tmp'),
            ).createSync();
          }
          next.accept(apple(frame: data));
        } else {
          final parent = q['parent'] as String;
          final n = int.parse(parent.split(':').last);
          visits.add(n);
          next.accept(
            apple(
              frame: _frame('', id, [3, 4], from: parent, playlist: 'Track $n')
                ..addAll(_image(444)),
            ),
          );
        }
      };
      expect(
        await next.syncArtwork(
          next.artworkGesture,
          restart: mode == 'Start over',
        ),
        mode != 'Stop',
      );
      await next.covers.settled;
      final cleared = mode == 'Start over';
      final cancelled = mode == 'Stop';
      expect(
        visits,
        cleared
            ? [0, 1, 2]
            : cancelled
            ? <int>[]
            : [2],
      );
      expect(next.artworkProgress?.deferred, cleared ? isEmpty : [2]);
      expect(
        next.artworkProgress?.total,
        cleared
            ? 9
            : cancelled
            ? 10
            : 12,
      );
      expect(next.artworkProgressTemporary, mode == 'failed disk write');
      final last = CoverStore(() async => dir.path);
      await last.start();
      if (cancelled || mode == 'failed disk write') {
        expect(last.artworkBookmark(player)?.deferred, [2]);
        expect(last.lastArtworkResult(player), isNull);
      } else {
        expect(last.artworkBookmark(player), isNull);
        expect(
          last.lastArtworkResult(player)?.deferred,
          cleared ? isNull : [2],
        );
      }
      _readOnly(b2);
    });
  }

  // A new folder order might only show up on the last overview page.
  // Each rejected window needs a complete recheck, including the second
  // failure. A successful retry must replace the provisional count.
  for (final mode in [
    'continue',
    'change before retry',
    'change before defer',
    'stop',
  ]) {
    test('Multi-page playlist retry, $mode', () async {
      final dir = await Directory.systemTemp.createTemp('retry-folders-');
      addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir.path);
      final r = await _start(b);
      final opened = <int>[], rechecked = <int>[], sections = <String>[];
      var serial = 0, folder = 0, failures = 0;
      var verifying = false;
      b.reply = (q) {
        final revision = 'folders${++serial}';
        final parent = q['parent'] as String?;
        final page = q['page'] as int? ?? 0;
        if (q['section'] case final String section) {
          if (section != 'Playlists') {
            sections.add(section);
            r.accept(apple(frame: _frame(section, revision, [99])));
            return;
          }
          verifying = failures != rechecked.length;
          r.accept(
            apple(frame: _frame(section, revision, [1, 2, 3, 4], more: true)),
          );
          return;
        }
        if (parent!.endsWith(':scroll') && r.appleSection == 'Playlists') {
          expect(page, 1);
          final last = _frame(
            'Playlists',
            revision,
            [4, 5, 6, 7],
            page: page,
            from: parent,
          );
          if (verifying) {
            rechecked.add(folder);
            if (mode == 'change before retry' && failures == 1 ||
                mode == 'change before defer' && failures == 3) {
              last['items'][3]['rowKey'] = 'e' * 32;
            }
            if (mode == 'stop') r.stopArtworkSync();
          }
          r.accept(apple(frame: last));
          return;
        }
        if (page == 0) {
          folder = int.parse(parent.split(':').last);
          opened.add(folder);
        }
        final long = folder == 2 || folder == 5;
        final items = !long
            ? [1, 2]
            : switch (page) {
                0 => [1, 2, 3, 4, 5],
                1 => [for (int n = 5; n <= 19; n++) n],
                _ => [for (int n = 11; n <= 19; n++) n],
              };
        final data = _frame(
          '',
          revision,
          items,
          page: page,
          from: parent,
          playlist: 'Track $folder',
          more: long && page < 2,
          gaps: page == 1 ? {19} : {},
        );
        if (page == 0) data.addAll(_image(700 + folder));
        final rows = data['items'] as List<Json>;
        if (page > 0) {
          for (final row in rows) {
            row.remove('position');
          }
        }
        if (page == 2 && (folder == 5 || failures == 0)) {
          rows.last['rowKey'] = 'd' * 32;
          failures++;
        }
        r.accept(apple(frame: data));
      };
      final done = await r.syncArtwork(r.artworkGesture, retryPlaylists: true);
      await r.covers.settled;
      _readOnly(b);
      final success = mode == 'continue';
      final reachedFive = success || mode == 'change before defer';
      expect(done, success);
      expect(rechecked, reachedFive ? [2, 5, 5] : [2]);
      expect(opened, [
        1,
        2,
        if (reachedFive) ...[2, 3, 4, 5, 5],
        if (success) ...[6, 7],
      ]);
      expect(sections, [
        'Songs',
        if (success) ...['Albums', 'Artists'],
      ]);
      final mark = r.artworkProgress!;
      expect(mark.deferred, success ? [5] : isEmpty);
      if (success) {
        // Seven headings, three sections, five small lists and one retry.
        expect(mark.total, 7 + 3 + 5 * 2 + 19);
        expect(mark.gaps, 0);
      } else if (mode != 'stop') {
        expect(r.pausedArtworkPlaylist, isNull);
      }
      final b2 = _Bridge(dir.path);
      final restarted = await _start(b2);
      await restarted.covers.start();
      expect(restarted.artworkProgress?.deferred, mark.deferred);
      expect(restarted.artworkPaused, !success);
      expect(b2.requests, isEmpty);
    });
  }

  for (final failure in [
    'twice',
    'success',
    'changed order',
    'wrong parent',
    'wrong collection',
    'stale revision',
    'stale row',
    'no option',
    'stop',
    'new player',
    'disconnect',
  ]) {
    test('Retry a failed return window, $failure', () async {
      final b = _Bridge();
      final r = await _start(b);
      var revision = 0, checks = 0, visits = 0, returns = 0;
      var done = false;
      final stages = <String>[];
      b.reply = (q) {
        expect(done, isFalse);
        final rev = 'r${++revision}';
        if (q['section'] case final String section) {
          stages.add(section);
          final page = _frame(section, rev, [if (section == 'Playlists') 0]);
          if (section == 'Playlists' && returns > checks) {
            checks++;
            if (failure == 'changed order') {
              page['items'][0]['subtitle'] = 'changed';
            }
            if (failure == 'stop') {
              r.stopArtworkSync();
              done = true;
            }
          }
          r.accept(apple(frame: page));
          return;
        }
        final page = q['page'] as int? ?? 0;
        final parent = q['parent'] as String;
        final back = parent.endsWith(':previous');
        if (page == 0 && !back) visits++;
        expect(visits, lessThanOrEqualTo(2));
        final data = _frame(
          '',
          rev,
          switch (page) {
            0 => [1, 2, 3, 4, 5],
            1 => [5, 6, 7, 8, 9],
            _ => [9, 10, 11, 12, 13],
          },
          page: page,
          from: parent,
          playlist: 'Track 0',
          more: page != 2,
          gaps: page == 1 && !back ? {6, 7} : {},
        );
        if (page == 0) {
          data.addAll(_image(200));
        } else {
          for (final row in data['items'] as List<Json>) {
            row.remove('position');
          }
        }
        final value = apple(frame: data);
        if (back) {
          returns++;
          if (failure != 'success' || returns == 1) {
            data['items'][2]['rowKey'] = 'e' * 32;
            switch (failure) {
              case 'wrong parent':
                data['requestedParent'] = 'ui:a:parent';
              case 'wrong collection':
                data['collectionId'] = 'other';
              case 'stale revision':
                data['revision'] = r.library['revision'];
              case 'stale row':
                data['items'][2]['id'] = r.libraryRows.first['id'];
              case 'new player':
                value['connectionSetup']['coverScope'] = other;
              case 'disconnect':
                value['authorized'] = false;
            }
          }
        }
        r.accept(value);
      };
      final ok = await r.syncArtwork(
        r.artworkGesture,
        retryPlaylists: failure != 'no option',
      );
      final finished = failure == 'twice' || failure == 'success';
      expect(
        ok,
        finished,
        reason:
            '$visits visits, $returns returns, $stages, ${r.artworkPauseReason}',
      );
      expect(visits, finished ? 2 : 1);
      expect(returns, visits);
      expect(
        checks,
        finished
            ? (failure == 'twice' ? 2 : 1)
            : {'changed order', 'stop'}.contains(failure)
            ? 1
            : 0,
      );
      expect(stages.contains('Artists'), finished);
      if (finished) {
        final mark = r.artworkProgress!;
        expect(mark.total, failure == 'success' ? 14 : 1);
        expect(mark.deferred, failure == 'twice' ? [1] : isEmpty);
      } else {
        expect(r.covers.artworkBookmark(player)?.deferred, isEmpty);
      }
      _readOnly(b);
    });
  }

  for (final scenario in [
    'twice',
    'second succeeds',
    'multiple',
    'off',
    'new order before retry',
    'new order before defer',
    'cancel before retry',
    'cancel before defer',
    'cancel after defer',
    'late duplicate',
    'background',
    'disconnect',
    'source change',
    'mutation',
    'lost covers',
    'wrong folder',
    'old button',
    'stale revision',
    'wrong parent',
    'wrong page',
    'invalidated',
    'filtered',
    'changed recheck',
    'reused folder',
    'same reply',
    'recycled id',
    'missing previous',
    'malformed credit',
    'old revision',
    'error reply',
    'header mismatch',
    'not last',
  ]) {
    test('Opt-in playlist retry, $scenario', () async {
      final dir = await Directory.systemTemp.createTemp('retry-proof-');
      addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir.path);
      final r = await _start(b);
      final detail = <int>[];
      final visits = <String>[];
      final current = <int, int>{};
      final expected = [
        'twice',
        'second succeeds',
        'multiple',
      ].contains(scenario);
      final twice = scenario == 'twice';
      final multiple = scenario == 'multiple';
      var revision = 0, checks = 0, failures = 0;
      String? prior;
      var item = 0;
      var cut = false;
      b.reply = (q) {
        expect(cut, isFalse);
        final rev = 'scan${++revision}';
        if (q['section'] case final String section) {
          visits.add(section);
          final overview = section == 'Playlists';
          final verifying =
              r.artworkActivity.startsWith('Verifying the order') &&
              failures > checks;
          final page = _frame(section, rev, overview ? [1, 2, 3, 4] : [98]);
          if (overview && verifying) {
            checks++;
            if ((scenario == 'new order before retry' && checks == 1) ||
                (scenario == 'new order before defer' && checks == 2)) {
              page['items'][3]['rowKey'] = 'a' * 32;
              cut = true;
            }
            if ((scenario == 'cancel before retry' && checks == 1) ||
                (scenario == 'cancel before defer' && checks == 2)) {
              r.stopArtworkSync();
              cut = true;
            }
          } else if (overview && scenario == 'reused folder' && checks == 1) {
            page['items'][1]['id'] = prior;
            cut = true;
          }
          r.accept(apple(frame: page));
          return;
        }
        final parent = q['parent'] as String;
        final n = q['page'] as int? ?? 0;
        if (n == 0) {
          item = int.parse(parent.split(':').last);
          detail.add(item);
          current.update(item, (n) => n + 1, ifAbsent: () => 1);
          if (item == 2) prior ??= parent;
          if (scenario == 'cancel after defer' && item == 3) {
            cut = true;
            r.stopArtworkSync();
            return;
          }
          expect(current[item], lessThanOrEqualTo(2));
        }
        final attempt = current[item]!;
        final issue =
            (item == 2 || multiple && item == 3) &&
            (scenario != 'second succeeds' || attempt == 1);
        final data = _frame(
          '',
          rev,
          [
            if (!issue) ...[
              91,
              92,
            ] else if (n == 0) ...[
              1,
              2,
              3,
              4,
              5,
            ] else
              for (int i = n == 1 ? 5 : 11; i <= 19; ++i) i,
          ],
          from: parent,
          page: n,
          more: issue && (n < 2 || scenario == 'not last'),
          playlist: 'Track $item',
          gaps: n == 1 ? {12, 13, 14, 15, 16, 17, 18, 19} : {},
        );
        final rows = data['items'] as List<Json>;
        if (n == 0) data.addAll(_image(801 + item));
        if (n != 0) {
          for (final row in rows) {
            row.remove('position');
          }
        }
        if (n != 2) {
          if (scenario == 'header mismatch' && item == 2 && n == 0) {
            data['title'] = 'Wrong';
            cut = true;
          }
          r.accept(apple(frame: data));
          return;
        }
        failures++;
        // A properly scoped terminal reply which cannot prove the ending.
        rows.last['rowKey'] = 'd' * 32;
        final reply = apple(frame: data);
        switch (scenario) {
          case 'background':
            r.setForeground(false);
            r.setForeground(true);
          case 'disconnect':
            reply['authorized'] = false;
          case 'source change':
            reply['state']['sourceEpoch'] = 'other';
          case 'mutation':
            reply['mutationPending'] = true;
          case 'lost covers':
            reply['state']['capabilities']['canReadCovers'] = false;
          case 'wrong folder':
            data['collectionId'] = 'different';
          case 'old button':
            rows[1]['id'] = r.libraryRows.first['id'];
          case 'stale revision':
            data['revision'] = r.library['revision'];
          case 'old revision':
            data['revision'] = 'scan6';
          case 'error reply':
            data['invalidated'] = true;
            reply['status'] = 'No reply. Try again.';
          case 'wrong parent':
            data['requestedParent'] = 'ui:some-other';
          case 'wrong page':
            data['page'] = 3;
          case 'invalidated':
            data['invalidated'] = true;
          case 'filtered':
            data['appleSongQuery'] = 'abc';
          case 'same reply':
            data['revision'] = 'old-failed-window';
          case 'recycled id':
            rows.last['id'] = 'ui:first-failed-page';
          case 'changed recheck':
            if (attempt == 2) data['scopeSource'] = Remote.mango;
          case 'missing previous':
            data.remove('previousId');
          case 'malformed credit':
            rows[2]['rowKey'] = '';
        }
        if (scenario == 'not last' || scenario == 'off') cut = true;
        r.accept(reply);
        if (scenario == 'late duplicate') {
          cut = true;
          r.accept(reply);
        }
      };
      final success = await r.syncArtwork(
        r.artworkGesture,
        retryPlaylists: scenario != 'off',
      );
      await r.covers.settled;
      final detailMsg =
          '$scenario $detail $checks checks $failures failures $visits ${r.artworkPauseReason}';
      expect(success, expected, reason: detailMsg);
      final mark = r.covers.artworkBookmark(player) ?? r.artworkProgress!;
      if (expected) {
        expect(visits.sublist(visits.length - 2), ['Albums', 'Artists']);
        expect(detail, multiple ? [1, 2, 2, 3, 3, 4] : [1, 2, 2, 3, 4]);
        expect(
          checks,
          multiple
              ? 4
              : twice
              ? 2
              : 1,
        );
        expect(
          mark.skipped,
          multiple
              ? 2
              : twice
              ? 1
              : 0,
        );
        expect(mark.total, 4 + 3 + (4 - mark.skipped) * 2);
        expect(mark.gaps, 0);
        expect(r.artworkPaused, isFalse);
        expect(r.covers.lookup(player, digest(variant(11))), variant(11));
      } else {
        expect(visits.contains('Albums'), isFalse);
        expect(visits.contains('Artists'), isFalse);
        expect(mark.skipped, scenario == 'cancel after defer' ? 1 : 0);
        expect(r.artworkPaused, scenario != 'disconnect');
        if (!{
          'cancel before defer',
          'new order before defer',
          'same reply',
          'recycled id',
          'changed recheck',
          'reused folder',
          'cancel after defer',
          'cancel before retry',
          'new order before retry',
        }.contains(scenario)) {
          expect(checks, 0, reason: detailMsg);
        }
        if (scenario.contains('new order')) {
          expect(r.pausedArtworkPlaylist, isNull);
        }
        expect(
          detail.length,
          lessThanOrEqualTo(
            scenario == 'cancel after defer'
                ? 4
                : {
                    'cancel before defer',
                    'new order before defer',
                    'same reply',
                    'recycled id',
                    'changed recheck',
                  }.contains(scenario)
                ? 3
                : 2,
          ),
        );
      }
      final numbers = multiple
          ? [2, 3]
          : twice || scenario == 'cancel after defer'
          ? [2]
          : <int>[];
      expect(mark.deferred, numbers);
      expect(mark.finished, success);
      _readOnly(b);
      final b2 = _Bridge(dir.path);
      final next = await _start(b2);
      await next.covers.start();
      expect(b2.requests, isEmpty);
      expect(next.artworkPaused, !success);
      expect(next.artworkProgress?.deferred ?? const <int>[], numbers);
      expect(next.covers.lastArtworkResult(other), isNull);
      if (numbers.isNotEmpty) {
        final receipt = File.fromUri(
          dir.uri.resolve('artwork-progress-v1.json'),
        );
        final text = await receipt.readAsString();
        for (final hidden in [
          'ui:',
          'scan',
          'Track',
          'Artist',
          'Playlists',
          player,
          'retry',
        ]) {
          expect(text, isNot(contains(hidden)));
        }
        if (success) {
          expect(next.artworkBookmark, isNull);
          expect(next.artworkProgress?.total, mark.total);
          expect(next.artworkProgress?.finished, isTrue);
          expect(next.pausedArtworkPlaylist, isNull);
          expect(
            await next.syncArtwork(next.artworkGesture, skipPlaylist: 2),
            isFalse,
          );
          expect(b2.requests, isEmpty);
        }
        await next.clearCovers();
        expect(next.artworkProgress, isNull);
        expect(await receipt.exists(), isFalse);
      }
    });
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      '$platform Artwork retry is per confirmation and the list is read-only',
      (t) async {
        t.view.physicalSize = const Size(320, 710);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final b = _Bridge();
        final r = Remote(b);
        await t.pumpWidget(DapRemoteApp(remote: r));
        await t.pumpAndSettle();
        r.accept(apple(frame: _frame('Playlists', 'before', [1, 2, 3])));
        await t.pump();
        await t.tap(find.text('Library').last);
        await t.pumpAndSettle();
        b.calls.clear();
        Future<void> press(String text) async {
          final candidate = find.text(text).last;
          await t.ensureVisible(candidate);
          await t.pumpAndSettle();
          await t.tap(candidate.hitTestable());
          await t.pumpAndSettle();
        }

        const choice =
            'Retry a playlist once. After two failed page checks, list it and continue.';
        final ios = platform == TargetPlatform.iOS;
        bool enabled() => ios
            ? t.widget<CupertinoSwitch>(find.byType(CupertinoSwitch)).value
            : t.widget<Switch>(find.byType(Switch)).value;
        await press('Sync all artwork');
        expect(enabled(), isFalse);
        await press(choice);
        expect(enabled(), isTrue);
        await press('Cancel');
        expect(b.calls, isEmpty);
        await press('Sync all artwork');
        expect(enabled(), isFalse);
        await press(choice);
        expect(enabled(), isTrue);
        expect(b.calls, isEmpty);
        var serial = 0, opens = 0;
        b.reply = (q) {
          final rev = 'ui${++serial}';
          if (q['section'] case final String section) {
            r.accept(
              apple(
                frame: _frame(section, rev, [if (section == 'Playlists') 1]),
              ),
            );
            return;
          }
          final page = q['page'] as int? ?? 0;
          if (page == 0) opens++;
          final reply = _frame(
            '',
            rev,
            [1, 2, 3],
            page: page,
            more: page == 0,
            playlist: 'Track 1',
            from: q['parent'] as String,
          );
          if (page == 0) reply.addAll(_image(100));
          if (page > 0) reply['items'][2]['rowKey'] = '5' * 32;
          r.accept(apple(frame: reply));
        };
        await press('Sync');
        expect(t.takeException(), isNull);
        expect(
          opens,
          2,
          reason:
              '${r.artworkActivity} ${r.artworkPauseReason} ${b.requests.map((q) => q['section'] ?? q['parent'])} ${r.artworkProgress?.total} syncing=${r.syncingArtwork}',
        );
        expect(r.artworkProgress?.deferred, [1]);
        expect(
          find.textContaining('1 checked · 0 missing · 1 playlist skipped'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(r'Artwork checked.*1 playlist skipped', dotAll: true),
          ),
          findsOneWidget,
        );
        final before = b.requests.length;
        await press('Deferred playlists');
        expect(find.textContaining('failed twice'), findsOneWidget);
        expect(find.textContaining('\n\n1\n\n'), findsOneWidget);
        await press('Done');
        expect(b.requests.length, before);
        await press('Sync all artwork');
        expect(enabled(), isFalse);
        await press('Cancel');
        expect(r.artworkProgress?.deferred, [1]);
        expect(b.requests.length, before);
        _readOnly(b);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );

    testWidgets(
      '$platform Artwork report stays legible at large type',
      (t) async {
        t.view.physicalSize = const Size(320, 670);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final b = _Bridge();
        final r = Remote(b);
        await t.pumpWidget(DapRemoteApp(remote: r));
        await t.pumpAndSettle();
        const numbers = [
          33,
          37,
          40,
          47,
          57,
          65,
          67,
          76,
          77,
          78,
          84,
          86,
          90,
          91,
        ];
        await r.covers.markArtwork(
          player,
          ArtworkBookmark(
            stage: ArtworkStage.artists,
            order: 'e' * 64,
            checked: 12366,
            missing: 1769,
            skipped: 14,
            deferred: numbers,
            finished: true,
          ),
        );
        r.accept(apple(frame: _frame('Playlists', 'fresh', [1, 2, 3])));
        await t.pump();
        await t.tap(find.text('Library').last);
        await t.pumpAndSettle();
        b.calls.clear();
        expect(find.text('Resume'), findsNothing);
        expect(find.textContaining('14 playlists skipped'), findsOneWidget);
        Future<void> tap(String text) async {
          final candidate = find.text(text).last;
          await t.ensureVisible(candidate);
          await t.pumpAndSettle();
          await t.tap(candidate.hitTestable());
          await t.pumpAndSettle();
        }

        await tap('Deferred playlists');
        expect(find.textContaining(numbers.join(', ')), findsOneWidget);
        await tap('Done');
        await tap('Sync all artwork');
        expect(find.textContaining('Retry a playlist'), findsOneWidget);
        await tap('Cancel');
        expect(b.calls, isEmpty);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
}
