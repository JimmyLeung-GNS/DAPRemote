import 'dart:convert';
import 'dart:io';

import 'package:dx340_phone/apple_library.dart' show Cover;
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apple_queue_test.dart' show appleQueue;
import 'cover_store_test.dart' show digest, encoded, hash, jpg, variant;
import 'mango_queue_test.dart' show mangoQueue, markedQueue;
import 'remote_test.dart' show FakeBridge;

class _Disk extends FakeBridge {
  _Disk(this.directory);
  final Directory directory;
  @override
  Future<dynamic> call(String method, [Json args = const {}]) {
    if (method == 'coverCacheDirectory') return Future.value(directory.path);
    return super.call(method, args);
  }
}

Json page(Json data, {bool enabled = true, bool images = true}) {
  data['connectionSetup'] = {'coverScope': 'a' * 32};
  final apple = data['state']['source'] == Remote.appleMusic;
  data['state']['capabilities'].addAll({
    'canReadQueueCovers': enabled,
    if (apple) 'canReadCovers': true else 'canReadMusicCovers': true,
  });
  if (images) {
    data['queue'][0]['thumbKey'] = hash;
    data['queue'][1]['thumbKey'] = hash;
    data['queue'][1]['thumb'] = encoded;
  }
  return data;
}

void main() {
  test(
    'a cold Apple queue and two restarts keep 73 ordered rows for 16 distinct picture keys',
    () async {
      // Same scale as the Pixel comparison. Only generated images and
      // fictional row identities cross this JSON snapshot boundary.
      final dir = await Directory.systemTemp.createTemp('dx-long-queue-');
      addTearDown(() => dir.delete(recursive: true));
      final pictures = List.generate(16, variant);
      final keys = pictures.map(digest).toList();
      const total = 73;
      // A cold sender delivers at most five new payloads per reply.
      // Later snapshots can reference keys alone or have provider misses.
      for (final pass in ['cold', 'references', 'provider miss']) {
        final disk = _Disk(dir);
        final r = Remote(disk);
        try {
          await r.covers.start();
          Json frame() => page(appleQueue(title: 'Song 0'), images: false);
          var previous = frame()
            ..['queue'] = []
            ..['queueRevision'] = ''
            ..['queuePage'] = {};
          r.accept(jsonEncode(previous));
          await r.enterTab(2);
          var offset = 0;
          var transmitted = 0;
          while (offset < total) {
            if (offset > 0) {
              expect(r.canExtendQueue, isTrue, reason: '$pass at $offset');
              await r.extendQueue();
            }
            final read = disk.calls.last;
            expect(read.$2['type'], 'GET_QUEUE');
            final args = object(read.$2['args']);
            expect(args['offset'], offset);
            if (offset > 0) expect(args['revision'], '0' * 64);
            final known = (args['knownCovers'] as List).cast<String>().toSet();
            if (pass != 'cold') expect(known, hasLength(16));
            r.accept(jsonEncode({...previous, 'queueLoading': true}));
            final rows = <Json>[];
            final send = <int>{};
            while (offset + rows.length < total && rows.length < 12) {
              final i = offset + rows.length;
              final art = i % keys.length;
              final key = keys[art];
              final payload =
                  !known.contains(key.substring(0, 16)) && !send.contains(art);
              if (payload && send.length == 5) break;
              if (payload) send.add(art);
              rows.add({
                'id': '$i',
                'title': 'Song $i',
                if (pass != 'provider miss') 'thumbKey': key,
                if (payload) 'thumb': base64Encode(pictures[art]),
              });
            }
            transmitted += send.length;
            final end = offset + rows.length;
            previous = frame()
              ..['queue'] = rows
              ..['queuePage'] = {
                'offset': offset,
                'total': total,
                'nextOffset': end == total ? null : end,
              };
            r.accept(jsonEncode(previous));
            expect(r.queue, hasLength(end));
            offset = end;
          }
          expect(transmitted, pass == 'cold' ? 16 : 0);
          for (final (i, row) in r.queue.indexed) {
            final shown = r.queueArtwork(i, row, editable: false).image;
            expect(shown, pictures[i % keys.length], reason: '$pass row $i');
          }
          expect(r.artwork, pictures.first);
          expect(disk.calls.every((c) => c.$2['type'] == 'GET_QUEUE'), isTrue);
          await r.covers.settled;
          expect(r.covers.savedCount, 16);
        } finally {
          r.dispose();
          await r.covers.settled;
        }
      }
    },
  );

  for (final apple in [false, true]) {
    Json list({bool images = false}) =>
        page(apple ? appleQueue() : markedQueue(active: 1), images: images);
    test(
      'Apple $apple keeps the exact queue thumbnail after restart and a provider miss',
      () async {
        final directory = await Directory.systemTemp.createTemp('dx-queue-');
        addTearDown(() => directory.delete(recursive: true));
        final disk = _Disk(directory);
        Future<Remote> open(Json data) async {
          final remote = Remote(disk);
          addTearDown(() async {
            remote.dispose();
            await remote.covers.settled;
          });
          await remote.covers.start();
          remote.accept(data);
          await remote.covers.settled;
          return remote;
        }

        final first = await open(list(images: true));
        expect(first.covers.savedCount, 1);
        final r = await open(list());
        expect(r.queueCover(0, r.queue.first), jpg);
        expect(r.queueCover(1, r.queue[1]), jpg);
        expect(r.queueCover(2, r.queue[2]), isNull);
        expect(r.artwork, jpg);
        expect(r.queue.first.containsKey('thumbKey'), isFalse);
        expect(r.queue.first.containsKey('thumb'), isFalse);
        expect(disk.calls, isEmpty);
        for (final change in <void Function(Json)>[
          (data) => data['connectionSetup']['coverScope'] = 'b' * 32,
          (data) => data['state']['sourceEpoch'] = 'other-session',
          (data) => data['state']['capabilities']['canReadQueueCovers'] = false,
          (data) => data['authorized'] = false,
          (data) => data['queueRevision'] = '2' * 64,
          (data) => data['queue'][0]['id'] = '44',
          (data) => data['queue'][0]['title'] = 'Unrelated',
          (data) => data['queue'][0]['thumbKey'] = 'a' * 64,
          (data) => data['queue'][0]['thumbKey'] = 'broken',
          (data) => data['queue'][0]['thumb'] = encoded,
          (data) => data['queue'][0]['id'] = data['queue'][1]['id'],
          (data) => data['queuePage']['total'] = 43,
          (data) => data['queueLoading'] = true,
          if (apple) (data) => data['state'].remove('appleQueueRevision'),
          if (!apple) (data) => data['queue'][0]['mangoTrackKey'] = 'b' * 32,
        ]) {
          final data = list();
          change(data);
          r.accept(data);
          expect(r.queueCover(0, r.queue.first), isNull);
        }
        final changed = variant(42);
        final update = list();
        update['queue'][0].addAll({
          'thumbKey': digest(changed),
          'thumb': base64Encode(changed),
        });
        r.accept(update);
        await r.covers.settled;
        final later = await open(list());
        expect(later.queueCover(0, later.queue.first), changed);
        expect(later.queueCover(1, later.queue[1]), jpg);
        await later.clearCovers();
        expect(later.queueCover(0, later.queue.first), isNull);
        expect(disk.calls, isEmpty);
      },
    );

    test(
      'Apple $apple leaves an incomplete queue cleared on recurring native snapshots',
      () async {
        final r = Remote(FakeBridge());
        addTearDown(r.dispose);
        Json partial() {
          final data = list(images: true);
          data['queue'][2]['thumbKey'] = 'd' * 64;
          return data;
        }

        r.accept(partial());
        expect(r.queueCover(0, r.queue.first), jpg);
        await r.clearCovers();
        r.accept(partial());
        expect(r.covers.length, 0);
        expect(r.queueCover(0, r.queue.first), isNull);
      },
    );

    test(
      'Apple $apple accepts a late payload for an unresolved queue hash',
      () {
        final r = Remote(FakeBridge());
        addTearDown(r.dispose);
        final empty = list(images: true);
        empty['queue'][1].remove('thumb');
        r.accept(empty);
        expect(r.queueCover(0, r.queue.first), isNull);
        r.accept(list(images: true));
        expect(r.queueCover(0, r.queue.first), jpg);
      },
    );
  }

  test(
    'a late thumbnail on the last page keeps the original queue and tap targets',
    () async {
      final bridge = FakeBridge();
      final r = Remote(bridge)
        ..accept(page(mangoQueue(count: 3, total: 6), images: false));
      addTearDown(r.dispose);
      await r.enterTab(2);
      await r.extendQueue();
      final second = page(mangoQueue(offset: 3, total: 6));
      second['queue'][1].remove('thumb');
      r.accept(second);
      expect(r.queue.length, 6);
      final original = r.queue[3];
      final gesture = r.queueGesture;
      expect(r.queueCover(3, original), isNull);
      r.accept(page(mangoQueue(offset: 3, total: 6)));
      expect(r.queueCover(3, original), jpg);
      expect(r.queueCover(0, r.queue.first), isNull);
      expect(r.queue[3], same(original));
      expect(r.queueGesture, same(gesture));
      expect(r.queue.length, 6);
      expect(r.queueOffset, 0);
      expect(
        bridge.calls
            .where((call) => call.$1 == 'send')
            .map((call) => call.$2['type']),
        ['GET_QUEUE'],
      );
    },
  );

  test(
    'Player reuses a preview only while Apple confirms its exact queue row',
    () async {
      final b = FakeBridge();
      final r = Remote(b)..accept(page(appleQueue()));
      addTearDown(r.dispose);
      expect(r.artwork, jpg);
      expect(
        b.calls.where((call) => call.$1 != 'coverCacheDirectory'),
        isEmpty,
      );
      for (final stale in [
        appleQueue(legacy: true),
        appleQueue(loading: true),
        appleQueue(now: 1),
        appleQueue(title: 'Another song'),
        appleQueue()..['state']['appleQueueItem'] = '1',
        appleQueue()..['queue'][1]['id'] = '0',
        appleQueue()..['state']['playbackState'] = 0,
        appleQueue(authorized: false),
      ]) {
        r.accept(page(stale));
        expect(r.artwork, isNull);
      }
      r.accept(page(appleQueue(playing: true)));
      expect(r.artwork, jpg);
      await r.clearCovers();
      expect(r.artwork, isNull);
    },
  );

  test(
    'Mango current artwork follows the track marker, never a duplicate title',
    () {
      final r = Remote(FakeBridge())..accept(page(markedQueue(active: 1)));
      addTearDown(r.dispose);
      expect(r.artwork, jpg);
      for (final stale in [
        markedQueue(active: 1)..['state']['mangoTrackKey'] = 'b' * 32,
        markedQueue(active: 1)..['state'].remove('mangoQueuePosition'),
        markedQueue(active: 1)..['queue'][0]['mangoPlayable'] = false,
        markedQueue(active: 3),
      ]) {
        r.accept(page(stale));
        expect(r.artwork, isNull);
      }
      r.accept(page(markedQueue(active: 1, playing: false)));
      expect(r.artwork, jpg);
      r.accept(page(markedQueue(active: 1), enabled: false));
      expect(r.artwork, isNull);
    },
  );

  test('Ask only an opted-in, scoped phone queue for images', () async {
    for (final enabled in [true, false]) {
      final b = FakeBridge();
      final r = Remote(b)..accept(page(appleQueue(), enabled: enabled));
      addTearDown(r.dispose);
      await r.enterTab(2);
      await r.readQueue();
      final call = b.calls.lastWhere((c) => c.$2['type'] == 'GET_QUEUE');
      expect(call.$2['args'], {
        'offset': 0,
        if (enabled) 'knownCovers': [hash.substring(0, 16)],
      });
      expect(r.queue.first.containsKey('thumb'), false);
      expect(r.queue[1].containsKey('thumb'), false);
      expect(r.queueCover(1, r.queue[1]), enabled ? jpg : null);
      expect(r.queueCover(2, r.queue[2]), isNull);
      expect(r.queueCover(0, r.queue[1]), isNull);
    }
  });

  test('A new Apple queue revision retires old image bindings', () async {
    final r = Remote(FakeBridge())..accept(page(appleQueue()));
    addTearDown(r.dispose);
    final oldRow = r.queue.first;
    r.accept(page(appleQueue(now: 1)));
    expect(r.queueCover(0, r.queue.first), isNull);
    r.accept(page(appleQueue(from: 1, now: 1), images: false));
    expect(r.queueCover(0, r.queue.first), isNull);
    expect(r.queueCover(0, oldRow), isNull);
    final ref = page(appleQueue(from: 1, now: 1), images: false);
    ref['queue'][0]['thumbKey'] = hash;
    r.accept(ref);
    expect(r.queueCover(0, r.queue.first), jpg);
    await r.clearCovers();
    r.accept(
      page(appleQueue(from: 1, now: 1), images: false)
        ..['queue'][0]['thumbKey'] = hash,
    );
    expect(r.queueCover(0, r.queue.first), isNull);
  });

  test(
    'Queue artwork is never inferred from duplicate titles or another player',
    () {
      final r = Remote(FakeBridge())..accept(page(mangoQueue()));
      addTearDown(r.dispose);
      expect(r.queue[0]['title'], r.queue[2]['title']);
      expect(r.queueCover(0, r.queue.first), jpg);
      expect(r.queueCover(2, r.queue.last), isNull);
      final ref = page(mangoQueue())
        ..['connectionSetup']['coverScope'] = 'b' * 32;
      ref['queue'][1].remove('thumb');
      r.accept(ref);
      expect(r.queueCover(0, r.queue.first), isNull);
    },
  );

  test(
    'Queue pages deny altered payloads, disabled previews and missing scope',
    () {
      for (final corrupt in <void Function(Json)>[
        (d) => d['queue'][1]['thumb'] = 'bad',
        (d) => d['queue'][0]['id'] = d['queue'][1]['id'],
        (d) => d['queuePage']['total'] = 0,
        (d) => d['authorized'] = false,
        (d) => d['state']['capabilities']['canReadCovers'] = false,
        (d) => d['connectionSetup'] = {},
      ]) {
        final data = page(appleQueue());
        corrupt(data);
        final r = Remote(FakeBridge())..accept(data);
        addTearDown(r.dispose);
        expect(r.covers.length, 0);
        expect(r.queueCover(1, r.queue[1]), isNull);
      }
    },
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform shows exact queue pictures without moving the tap target',
      (t) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(375, 812);
        addTearDown(t.view.reset);
        final r = Remote(FakeBridge());
        await t.pumpWidget(DX340App(remote: r));
        await t.pumpAndSettle();
        r.accept(page(appleQueue(), images: false));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('tab-2')).hitTestable().last);
        await t.pumpAndSettle();
        final row = find.text('Second');
        final before = t.getRect(row);
        r.accept(page(appleQueue()));
        await t.pumpAndSettle();
        expect(t.getRect(row), before);
        expect(
          find.byWidgetPredicate(
            (w) => w is Cover && w.bytes != null && w.size == 36,
          ),
          findsNWidgets(2),
        );
        expect(
          find.bySemanticsLabel(RegExp('current song paused')),
          findsOneWidget,
        );
        await r.clearCovers();
        await t.pumpAndSettle();
        expect(t.getRect(row), before);
        await t.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}
