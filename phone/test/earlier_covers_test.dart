import 'dart:convert';
import 'dart:io';

import 'package:dx340_phone/main.dart' show DX340App;
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apple_library_test.dart' show apple;
import 'continuous_library_test.dart' show assisted;
import 'cover_store_test.dart' show digest, variant;
import 'remote_test.dart' show FakeBridge;

class _Bridge extends FakeBridge {
  _Bridge([this.directory]);
  final String? directory;
  @override
  Future<dynamic> call(String method, [Json args = const {}]) {
    if (method == 'coverCacheDirectory') return Future.value(directory);
    return super.call(method, args);
  }
}

// Six forward windows reveal three pictures out of every four. The last
// window reaches the bottom after a shorter step. On the way back, the
// earlier hidden tiles land in the middle of a different window.
Json _window(
  int page, {
  String section = 'Songs',
  bool back = false,
  bool pictures = true,
  bool positions = true,
  bool detail = false,
  String prefix = 'a',
  int end = 5,
}) {
  final last = page == end;
  final first = page == 0 ? 0 : page * 4 - (back || last ? 2 : 0);
  final tag = back ? 'b$page' : '$prefix$page';
  final parent = back
      ? 'ui:${page + 1 == end ? "a" : "b"}${page + 1}:previous'
      : page == 0
      ? null
      : 'ui:$prefix${page - 1}:scroll';
  final m =
      assisted(
        tag,
        page,
        List.generate(4, (i) => first + i),
        from: parent,
        positions: positions,
        folders: section == 'Playlists' && !detail,
        end: last,
        collection: detail ? 'detail' : '$prefix-$section',
      )..addAll({
        if (!detail) 'appleSection': section,
        'appleLayout': section == 'Songs' || detail ? 'tracks' : 'playlists',
        'title': detail ? 'Track 0' : section,
        'scopeSource': Remote.appleMusic,
        'scopeEpoch': 'live-${Remote.appleMusic}',
        'atEnd': false,
      });
  for (var i = 0; i < 4; i++) {
    final index = first + i;
    final row = m['items'][i] as Json;
    row['rowKey'] = index.toRadixString(16).padLeft(32, '0');
    if (pictures && (i < 3 || last)) {
      final v = variant(index);
      row['thumbKey'] = digest(v);
      row['thumb'] = base64Encode(v);
    }
  }
  return m;
}

Future<Remote> _filled(
  _Bridge b, {
  String section = 'Songs',
  bool detail = false,
  bool positions = true,
  int end = 5,
}) async {
  Json forward(int p) => _window(
    p,
    section: section,
    detail: detail,
    positions: positions,
    end: end,
  );
  final first = forward(0);
  final r = Remote(b)
    ..accept(
      apple(frame: detail ? _window(0, section: 'Playlists', end: 0) : first),
    );
  addTearDown(r.dispose);
  await r.enterTab(1);
  if (detail) {
    await r.activateRow(r.listIdentity!, 0, r.libraryRows.first);
    first['requestedParent'] = b.calls.single.$2['parent'];
    r.accept(apple(frame: first));
  }
  for (int i = 1; i <= end; i++) {
    r.userScrolled(1);
    final next = r.extendLibrary();
    expect(r.appending, isTrue);
    r.accept(apple(frame: forward(i)));
    await next;
    expect(r.libraryInvalidated, isFalse);
  }
  await r.covers.settled;
  b.calls.clear();
  return r;
}

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  for (final (section, detail) in [
    ('Songs', false),
    ('Playlists', false),
    ('Songs', true),
  ]) {
    test(
      'A confirmed look back fills numbered $section, detail=$detail without moving the phone list',
      () async {
        final b = _Bridge();
        final r = await _filled(b, section: section, detail: detail);
        final list = r.libraryRows;
        final offset = r.listScrollLocation;
        final location = r.listLocation!;
        final rows = list.map((r) => r['position']).toList();
        expect(rows, List.generate(22, (i) => i));
        expect(
          list
              .where((row) => r.thumbnail(row) == null)
              .map((r) => r['position']),
          [3, 7, 11, 15],
        );
        expect(r.earlierCovers, isTrue);
        expect(r.canSaveSection, isTrue);
        expect(await r.saveSection(location), isFalse);
        expect(b.calls, isEmpty);
        final job = r.saveSection(location, earlier: true);
        for (int step = 1; step <= 4; step++) {
          final page = 5 - step;
          final reply = _window(
            page,
            section: section,
            detail: detail,
            back: true,
          );
          expect(b.calls, hasLength(step));
          expect(b.calls.last.$1, 'browse');
          expect(
            b.calls.last.$2.keys,
            unorderedEquals(['parent', 'page', 'knownCovers']),
          );
          expect(b.calls.last.$2['parent'], reply['requestedParent']);
          expect(b.calls.last.$2['page'], page);
          expect(r.savingSection, isTrue);
          expect(r.coverPage, step);
          r.accept(apple(frame: {'loading': true}));
          r.accept(apple(frame: reply));
          await _tick();
          expect(r.libraryInvalidated, isFalse);
          expect(r.listHasMore, isFalse);
        }
        expect(await job, isTrue);
        expect(r.savingSection, isFalse);
        expect(r.libraryRows.map((r) => r['position']), rows);
        expect(r.listLocation, same(location));
        expect(r.listScrollLocation, same(offset));
        for (final row in list) {
          expect(r.thumbnail(row), variant(row['position'] as int));
        }
        expect(b.calls, hasLength(4));
      },
    );
  }

  test(
    'A repair can still reach a later playlist after looking back',
    () async {
      final b = _Bridge();
      final r = await _filled(b, section: 'Playlists', end: 9);
      final location = r.listLocation!;
      expect(r.missingLibraryCovers, 1);
      final previous = r.saveSection(location, earlier: true);
      for (var p = 8; p >= 5; p--) {
        r.accept(
          apple(
            frame: _window(
              p,
              section: 'Playlists',
              back: true,
              pictures: false,
              end: 9,
            ),
          ),
        );
        await _tick();
      }
      expect(await previous, isTrue);
      expect(r.page, 5);
      expect(r.missingLibraryCovers, 1);
      expect(r.thumbnail(r.libraryRows[31]), isNull);
      b.calls.clear();
      final repair = r.findLibraryCovers(location, visible: [31]);
      await _tick();
      expect(b.calls.single.$2['section'], 'Playlists');
      for (var p = 0; p <= 7; p++) {
        r.accept(
          apple(
            frame: _window(p, section: 'Playlists', prefix: 'new', end: 9),
          ),
        );
        await _tick();
      }
      expect(b.calls.last.$2['parent'], 'ui:new7:31');
      final detail = _window(0, detail: true, end: 0, prefix: 'details')
        ..['requestedParent'] = 'ui:new7:31'
        ..['title'] = 'Track 31'
        ..['thumbKey'] = digest(variant(31))
        ..['thumb'] = base64Encode(variant(31));
      r.accept(apple(frame: detail));
      await _tick();
      expect(b.calls.last.$2['section'], 'Playlists');
      r.accept(
        apple(
          frame: _window(0, section: 'Playlists', prefix: 'again', end: 9),
        ),
      );
      expect(await repair, 1);
      expect(b.calls.every((c) => c.$1 == 'browse'), isTrue);
    },
  );

  test(
    'Look back cannot play and a subsequent tap uses the new live row',
    () async {
      final b = _Bridge();
      final r = await _filled(b);
      final previous = r.saveSection(r.listLocation!, earlier: true);
      r.stopSavingSection();
      r.accept(apple(frame: _window(4, back: true)));
      expect(await previous, isFalse);
      expect(b.calls.single.$1, 'browse');
      expect(r.libraryRows[15]['id'], 'ui:a3:15');
      await r.activateRow(r.listIdentity!, 15, r.libraryRows[15]);
      expect(b.calls, hasLength(2));
      expect(b.calls.last.$2['args'], {'item': 'ui:b4:15', 'revision': 'b4'});
    },
  );

  test(
    'Look back keeps the exact restored rows after restart with no payloads',
    () async {
      final dir = await Directory.systemTemp.createTemp('earlier-apple-covers');
      addTearDown(() => dir.delete(recursive: true));
      final b = _Bridge(dir.path);
      final r = await _filled(b, end: 2);
      final job = r.saveSection(r.listLocation!, earlier: true);
      for (final page in [1, 0]) {
        r.accept(apple(frame: _window(page, back: true, end: 2)));
        await _tick();
      }
      expect(await job, isTrue);
      expect(r.earlierCovers, isFalse);
      expect(b.calls, hasLength(2));
      final again = Remote(_Bridge(dir.path));
      addTearDown(again.dispose);
      again.accept(apple(frame: _window(0, pictures: false)));
      await again.enterTab(1);
      await again.covers.start();
      expect(again.thumbnail(again.libraryRows[3]), variant(3));
    },
  );

  for (final issue in [
    'missing position',
    'different number',
    'key',
    'title',
    'artist',
    'playability',
    'parent',
    'reused revision',
    'reused ID',
    'distant ID',
    'covered gap',
    'reused previous',
    'changed epoch',
    'wrong source',
    'different collection',
    'search',
    'skipped page',
    'appended item',
    'no next',
    'mixed positions',
    'wrong layout',
    'at end',
  ]) {
    test(
      'Earlier cover check rejects $issue before storing any new picture',
      () async {
        final b = _Bridge();
        final r = await _filled(b);
        final job = r.saveSection(r.listLocation!, earlier: true);
        final next = _window(4, back: true);
        final row = next['items'][1] as Json;
        switch (issue) {
          case 'missing position':
            for (final t in next['items']) {
              t.remove('position');
            }
          case 'different number':
            row['position'] = 33;
          case 'key':
            row['rowKey'] = 'f' * 32;
          case 'title':
            row['title'] = 'New';
          case 'artist':
            row['subtitle'] = 'Other';
          case 'playability':
            row['playable'] = false;
          case 'parent':
            next['requestedParent'] = 'ui:old:previous';
          case 'reused revision':
            next['revision'] = 'a0';
          case 'reused ID':
            row['id'] = 'ui:a5:19';
          case 'distant ID':
            row['id'] = 'ui:a0:0';
          case 'covered gap':
            next['items'] = next['items'].take(2).toList();
          case 'reused previous':
            next['previousId'] = 'ui:a5:previous';
          case 'changed epoch':
            next['scopeEpoch'] = 'retired';
          case 'wrong source':
            next['scopeSource'] = Remote.mango;
          case 'different collection':
            next['collectionId'] = 'unrelated';
          case 'search':
            next['appleSongQuery'] = 'term';
          case 'skipped page':
            next['page'] = 3;
            next['nextPage'] = 4;
          case 'appended item':
            next['items'] = [
              ...next['items'] as List,
              {...row, 'id': 'ui:b4:55', 'position': 55},
            ];
          case 'no next':
            next['nextPage'] = null;
          case 'mixed positions':
            row.remove('position');
          case 'wrong layout':
            next['appleLayout'] = 'list';
          case 'at end':
            next['atEnd'] = true;
        }
        r.accept(apple(frame: next));
        expect(await job, isFalse);
        expect(r.libraryInvalidated, isTrue);
        expect(b.calls, hasLength(1));
        expect(r.covers.length, 18);
      },
    );
  }

  for (final stop in [
    'stop',
    'tab',
    'disconnect',
    'background',
    'permission',
    'filter',
    'wake',
  ]) {
    test('Look back stops after $stop without another browse', () async {
      final b = _Bridge();
      final r = await _filled(b);
      final job = r.saveSection(r.listLocation!, earlier: true);
      switch (stop) {
        case 'stop':
          r.stopSavingSection();
        case 'tab':
          await r.enterTab(0);
        case 'disconnect':
          r.accept(apple(authorized: false));
        case 'background':
          r.setForeground(false);
        case 'permission':
          r.accept(apple(frame: {'loading': true}, covers: false));
        case 'filter':
          r.editAppleFilter(r.listLocation, filtering: true);
        case 'wake':
          r.accept(apple(frame: {'loading': true}, wake: false));
      }
      expect(r.savingSection, isFalse);
      if (stop != 'disconnect') r.accept(apple(frame: _window(4, back: true)));
      expect(await job, isFalse);
      expect(b.calls, hasLength(1));
    });
  }

  test('Unnumbered, filtered and unrelated lists cannot look back', () async {
    for (final variant in [
      'unnumbered',
      'filter',
      'artist',
      'unknown',
      'missing permission',
      'wrong epoch',
    ]) {
      final b = _Bridge();
      final s = variant == 'artist'
          ? 'Artists'
          : variant == 'unknown'
          ? 'Other'
          : 'Songs';
      final r = await _filled(
        b,
        section: s,
        positions: variant != 'unnumbered',
      );
      if (variant == 'filter') {
        r.editAppleFilter(r.listLocation, filtering: true);
      }
      if (variant == 'missing permission') {
        r.accept(apple(frame: _window(5), covers: false));
      }
      if (variant == 'wrong epoch') {
        r.accept(apple(frame: _window(5)..['scopeEpoch'] = 'retired'));
      }
      expect(r.canSaveSection, isFalse, reason: variant);
      expect(await r.saveSection(r.listLocation!, earlier: true), isFalse);
      expect(b.calls, isEmpty);
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform confirms Look back at the bottom with a compact bar',
      (t) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        t.view.physicalSize = const Size(320, 728);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final b = _Bridge();
        final r = Remote(b);
        await t.pumpWidget(DX340App(remote: r));
        await t.pumpAndSettle();
        r.accept(apple(frame: _window(0, section: 'Playlists', end: 1)));
        await t.pump();
        await t.tap(find.text('Library').last);
        await t.pumpAndSettle();
        if (!r.appending) {
          r.userScrolled(1);
          r.extendLibrary();
          await t.pump();
        }
        r.accept(apple(frame: _window(1, section: 'Playlists', end: 1)));
        await t.pumpAndSettle();
        b.calls.clear();
        final check = find.byTooltip('Check earlier covers');
        expect(check, findsOneWidget);
        await t.tap(check);
        await t.pumpAndSettle();
        expect(find.textContaining('can wake the player'), findsOneWidget);
        await t.tap(find.text('Cancel').last);
        await t.pumpAndSettle();
        expect(b.calls, isEmpty);
        await t.tap(check);
        await t.pumpAndSettle();
        await t.tap(find.text('Check covers'));
        await t.pump();
        expect(b.calls.single.$2['parent'], 'ui:a1:previous');
        expect(find.byTooltip('Stop saving covers'), findsOneWidget);
        r.accept(
          apple(frame: _window(0, section: 'Playlists', end: 1, back: true)),
        );
        await t.pumpAndSettle();
        await t.pump(const Duration(seconds: 4));
        expect(b.calls, hasLength(1));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}
