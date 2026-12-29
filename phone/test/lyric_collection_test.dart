import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dx340_phone/lyric_store.dart';
import 'package:dx340_phone/lyrics.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter_test/flutter_test.dart';
import 'remote_test.dart' show FakeBridge, snapshot;

final player = 'd' * 32;
const apple = Remote.appleMusic, mango = Remote.mango;
const recording = SongQuery('Signal', 'Test artist', 'Album #1', 58001);
const cues = '[00:00.10]First marker\n[00:05.00]Second marker';
Json entry([Json patch = const {}]) => {
  'title': recording.title,
  'artist': recording.artist,
  'album': recording.album,
  'durationMs': recording.durationMs,
  'lrc': cues,
  ...patch,
};
Uint8List collection(
  List<Object?> items, [
  String format = 'dx340-lyrics-v1',
]) => utf8.encode(jsonEncode({'format': format, 'songs': items}));
Json connected(String source, {bool access = true, String epoch = 'a'}) {
  final data = snapshot(
    source: source,
    epoch: epoch,
    caps: {
      'canReadMusicLyrics': access,
      'canBrowse': true,
      'canBrowseMusicFolder': true,
      'appleSections': true,
    },
  );
  data['connectionSetup'] = {'coverScope': player, 'savedName': 'Test player'};
  data['state'] = <String, dynamic>{
    ...data['state'],
    ...(entry()
      ..remove('lrc')
      ..remove('durationMs')),
    'duration': recording.durationMs,
    'playbackState': 2,
    'playing': false,
    'musicLyricsKey': 'b' * 64,
    'lyricsKey': 'c' * 64,
  };
  return data;
}

class _Reply extends FakeBridge {
  Json result = {'code': 'LYRICS_UNAVAILABLE'};
  @override
  Future<dynamic> call(String method, [Json args = const {}]) async {
    calls.add((method, args));
    if (method == 'lyrics') return result;
    return null;
  }
}

void main() {
  late Directory tmp;
  late LyricStore store;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('collection-');
    store = LyricStore(() async => tmp.path);
  });
  tearDown(() async {
    await tmp.delete(recursive: true);
  });
  Future<LyricCollection> prepared(String source) async =>
      (await LyricCollection.prepare(collection([entry()]), player, source))!;
  group('Updating a local collection', () {
    const second = SongQuery('Second song', 'Test artist', 'Album #1', 58001);
    const third = SongQuery('Third song', 'Test artist', 'Album #1', 58001);
    const revised = '[00:00.10]Updated marker\n[00:05.00]Updated line';
    Future<LyricCollection> batch(
      List<Json> rows, [
      String source = apple,
    ]) async =>
        (await LyricCollection.prepare(collection(rows), player, source))!;
    Future<String?> marker(
      LyricStore disk,
      SongQuery song, [
      String source = apple,
    ]) async => (await disk.fromCollection(
      song,
      player,
      source,
    ))?.document.lines.first.text;
    Future<LyricCollection> seed({
      bool modern = true,
      String source = apple,
    }) async {
      final first = await batch([
        entry(),
        entry({'title': second.title}),
      ], source);
      expect(
        await store.installCollection(first, includeArtists: modern),
        isTrue,
      );
      return first;
    }

    Future<LyricCollection> fresh([String source = apple]) => batch([
      entry({'lrc': revised}),
      entry({'title': third.title}),
      entry({'title': 'bad', 'album': ''}),
      entry({'title': 'duplicate'}),
      entry({'title': 'duplicate'}),
    ], source);
    for (final source in [mango, apple]) {
      for (final replace in [false, true]) {
        test(
          '$source keeps unlisted songs, priority and individual saves, refresh=$replace',
          () async {
            final first = await seed(source: source);
            expect(await store.setCollectionFirst(first.id, true), isTrue);
            final single = recording.storageKey(player, source)!;
            expect(
              await store.save(
                single,
                SavedLyrics(LyricDocument.parse('[00:00]My choice')!, 'import'),
              ),
              isTrue,
            );
            final plan = (await store.reviewCollection(await fresh(source)))!;
            expect(
              (plan.added, plan.changed, plan.skipped, plan.total),
              (1, 1, 3, 3),
            );
            expect(await marker(store, recording, source), 'First marker');
            expect(await marker(store, third, source), isNull);
            expect(
              await store.updateCollection(
                plan,
                replaceChanged: replace,
                active: () => true,
              ),
              isTrue,
            );
            final disk = LyricStore(() async => tmp.path);
            expect(await disk.collectionCount(first.id), 3);
            expect(await disk.collectionFirst(first.id), isTrue);
            expect(
              await marker(disk, recording, source),
              replace ? 'Updated marker' : 'First marker',
            );
            expect(await marker(disk, second, source), 'First marker');
            expect(await marker(disk, third, source), 'First marker');
            expect(
              await marker(disk, third, source == apple ? mango : apple),
              isNull,
            );
            expect(
              (await disk.read(single))!.document.lines.first.text,
              'My choice',
            );
            final next = (await disk.reviewCollection(await fresh(source)))!;
            expect(
              (next.added, next.changed, next.total),
              (0, replace ? 0 : 1, 3),
            );
            expect(
              await disk.updateCollection(
                next,
                replaceChanged: false,
                active: () => true,
              ),
              isFalse,
            );
            expect(
              await disk.updateCollection(
                plan,
                replaceChanged: true,
                active: () => true,
              ),
              isFalse,
            );
          },
        );
      }
    }
    test(
      'an older collection keeps exact lookups and can gain title search',
      () async {
        await seed(modern: false);
        final plan = (await store.reviewCollection(await fresh()))!;
        expect(
          await store.updateCollection(
            plan,
            replaceChanged: false,
            active: () => true,
          ),
          isTrue,
        );
        expect(await marker(store, second), 'First marker');
        expect(
          (await store.lookupCollection(
            third,
            player,
            apple,
            listOnly: true,
            titleOnly: true,
          ))!.versions.single.title,
          third.title,
        );
        final upgrade = (await store.reviewCollection(
          await batch([
            entry(),
            entry({'title': second.title}),
          ]),
        ))!;
        expect(upgrade.changed, 2);
        expect(
          await store.updateCollection(
            upgrade,
            replaceChanged: true,
            active: () => true,
          ),
          isTrue,
        );
        expect(
          (await store.lookupCollection(
            second,
            player,
            apple,
            listOnly: true,
            titleOnly: true,
          ))!.versions.single.title,
          second.title,
        );
        expect(await marker(store, third), 'First marker');
      },
    );
    test(
      'refuses missing scopes, changed grants and replacement during review',
      () async {
        final first = await seed();
        expect(await store.reviewCollection(await fresh(mango)), isNull);
        final plan = (await store.reviewCollection(await fresh()))!;
        var checks = 0;
        expect(
          await store.updateCollection(
            plan,
            replaceChanged: true,
            active: () => ++checks == 1,
          ),
          isFalse,
        );
        expect(checks, greaterThan(1));
        expect(await marker(store, recording), 'First marker');
        expect(tmp.listSync(), hasLength(1));
        expect(await store.removeCollection(first.id), isTrue);
        expect(
          await store.updateCollection(
            plan,
            replaceChanged: true,
            active: () => true,
          ),
          isFalse,
        );
        final different = await batch([
          entry({'title': second.title}),
          entry({'title': 'Different'}),
        ]);
        expect(
          await store.installCollection(different, includeArtists: true),
          isTrue,
        );
        expect(
          await store.updateCollection(
            plan,
            replaceChanged: true,
            active: () => true,
          ),
          isFalse,
        );
        expect(await marker(store, third), isNull);
        expect(tmp.listSync(), hasLength(1));
      },
    );
    test(
      'never updates a damaged collection or trusts the previous review',
      () async {
        await seed();
        final more = await fresh();
        final plan = (await store.reviewCollection(more))!;
        final file = tmp.listSync().single as File;
        final original = await file.readAsBytes();
        final body = 4 + ByteData.sublistView(original).getUint32(0);
        for (final bytes in [
          original.sublist(0, original.length - 3),
          Uint8List.fromList(original)
            ..[body + recording.album.length + 14] ^= 1,
          Uint8List.fromList(original)..[0] = 255,
        ]) {
          await file.writeAsBytes(bytes);
          expect(await store.reviewCollection(more), isNull);
          expect(
            await store.updateCollection(
              plan,
              replaceChanged: true,
              active: () => true,
            ),
            isFalse,
          );
          expect(await file.readAsBytes(), orderedEquals(bytes));
          expect(tmp.listSync(), hasLength(1));
        }
      },
    );
    test('never silently drops a recording at the collection limit', () async {
      await seed();
      final many = await batch(
        List.generate(
          LyricCollection.maxSongs - 1,
          (i) => entry({'title': 'Extra $i'}),
        ),
      );
      final plan = (await store.reviewCollection(many))!;
      expect(plan.total, LyricCollection.maxSongs + 1);
      expect(plan.canApply(replaceChanged: false), isFalse);
      expect(
        await store.updateCollection(
          plan,
          replaceChanged: false,
          active: () => true,
        ),
        isFalse,
      );
      expect(await store.collectionCount(plan.id), 2);
      expect(tmp.listSync(), hasLength(1));
    });
  });
  test(
    'rejects bad envelopes, huge inputs, invalid sources and unscoped players',
    () async {
      for (final bytes in [
        Uint8List(0),
        Uint8List.fromList([0xff]),
        collection([]),
        collection([entry()], 'v0'),
        Uint8List(LyricCollection.maxBytes + 1),
        collection(List.filled(LyricCollection.maxSongs + 1, null)),
        utf8.encode('{"format":"dx340-lyrics-v1","songs":{}}'),
      ]) {
        expect(await LyricCollection.prepare(bytes, player, mango), isNull);
      }
      expect(
        await LyricCollection.prepare(collection([entry()]), 'bad', apple),
        isNull,
      );
      expect(
        await LyricCollection.prepare(collection([entry()]), player, 'other'),
        isNull,
      );
      expect(await store.collectionCount('../a'), -1);
      expect(await store.removeCollection('../a'), isFalse);
      expect(tmp.listSync(), isEmpty);
    },
  );
  test(
    'any duplicate is excluded, even malformed, and timestamps must fit',
    () async {
      final invalid = <Object?>[
        entry(),
        entry({'lrc': null}),
        entry({'artist': ' '}),
        entry({'title': 'Other', 'lrc': '[ti:Wrong]\n$cues'}),
        entry({'title': 'Alt1', 'lrc': '\ufeff[ti:Wrong]\n$cues'}),
        entry({'title': 'Live', 'lrc': '[ar:Another]\n$cues'}),
        entry({'title': 'Alt', 'lrc': '[al:Live]\n$cues'}),
        entry({'title': 'Plain', 'lrc': 'Plain text'}),
        entry({'title': 'Wrong end', 'lrc': '[01:00.00]Late'}),
        entry({'title': 'Word', 'lrc': '[00:01]Start <01:00.00>end'}),
        entry({'title': 'No album', 'album': ''}),
        entry({'durationMs': -1}),
        entry({'durationMs': true}),
        entry({'title': 'No cues', 'lrc': '[00:00.00]'}),
        entry({'title': 'Huge', 'lrc': 'a' * 65537}),
        null,
        {},
        'ignore',
      ];
      final plan = await LyricCollection.prepare(
        collection([
          ...invalid,
          entry({
            'title': 'Valid',
            'lrc': '[ti:Valid]\n[ar:Test artist]\n$cues',
          }),
        ]),
        player,
        apple,
      );
      expect(plan!.count, 1);
      expect(plan.skipped, invalid.length);
      expect(await store.installCollection(plan), isTrue);
      expect(await store.fromCollection(recording, player, apple), isNull);
      expect(await store.count(), 0);
    },
  );
  test(
    'keeps only the album label and words and isolates each recording, player and source',
    () async {
      final plan = await prepared(mango);
      expect(await store.collectionCount(plan.id), 0);
      expect(await store.installCollection(plan), isTrue);
      final fresh = LyricStore(() async => tmp.path);
      expect(await fresh.collectionCount(plan.id), 1);
      final match = await fresh.fromCollection(recording, player, mango);
      expect(match!.document.lines.last.text, 'Second marker');
      expect(match.document.lines.last.atMs, 5000);
      for (final song in [
        const SongQuery('Signal', 'Test artist', 'Album #1', 58000),
        const SongQuery('Signal', 'Test artist', 'Live', 58001),
        const SongQuery('Signal', 'Test artist', '', 58001),
        const SongQuery('Signal', 'Test artist', 'Album #1', 58002),
        const SongQuery('Signal', 'Artist', 'Album #1', 58001),
        const SongQuery('SIGNAL', 'Test artist', 'Album #1', 58001),
      ]) {
        expect(await fresh.fromCollection(song, player, mango), isNull);
      }
      expect(await fresh.fromCollection(recording, player, apple), isNull);
      expect(await fresh.fromCollection(recording, 'e' * 32, mango), isNull);
      expect(await fresh.installCollection(plan), isFalse);
      final file = tmp.listSync().single as File;
      final bytes = await file.readAsBytes();
      final text = utf8.decode(bytes.sublist(4));
      expect(text, contains(recording.album));
      for (final identity in [
        recording.title,
        recording.artist,
        player,
        mango,
      ]) {
        expect(text.contains(identity), isFalse);
      }
      await file.writeAsBytes([
        ...bytes.take(4),
        ...utf8.encode(text.replaceFirst('marker', 'change')),
      ]);
      expect(await fresh.fromCollection(recording, player, mango), isNull);
      await file.writeAsBytes([...bytes.take(bytes.length - 1)]);
      expect(await fresh.collectionCount(plan.id), -1);
      await file.writeAsBytes([255, 255, 255, 255, ...bytes.skip(4)]);
      expect(await fresh.collectionCount(plan.id), -1);
      await file.writeAsString('{');
      expect(await fresh.collectionCount(plan.id), -1);
      expect(await fresh.installCollection(plan), isFalse);
      expect(await fresh.removeCollection(plan.id), isTrue);
      expect(await fresh.collectionCount(plan.id), 0);
    },
  );
  test(
    'Apple collection survives a whole-second duration on either visit',
    () async {
      for (final (saved, live) in [(305674, 305000), (305000, 305674)]) {
        final batch = await LyricCollection.prepare(
          collection([
            entry({'durationMs': saved}),
            entry({'durationMs': live, 'album': 'Live', 'lrc': '[00:10]Other'}),
          ]),
          player,
          apple,
        );
        expect(await store.installCollection(batch!), isTrue);
        final fresh = LyricStore(() async => tmp.path);
        final song = SongQuery(
          recording.title,
          recording.artist,
          recording.album,
          live,
        );
        final found = await fresh.lookupCollection(song, player, apple);
        expect(found?.lyrics?.document.lines.first.text, 'First marker');
        expect(found?.versions, isEmpty);
        expect(await fresh.fromCollection(song, player, mango), isNull);
        expect(await fresh.count(), 0);
        expect(await fresh.removeCollection(batch.id), isTrue);
      }
    },
  );

  test(
    'a precision change cannot resolve two edits or cross a second',
    () async {
      SongQuery query(int ms) =>
          SongQuery(recording.title, recording.artist, recording.album, ms);
      final plan = await LyricCollection.prepare(
        collection([
          for (var i = 0; i < 25; i++) entry({'album': 'Another $i'}),
          entry({'durationMs': 305674}),
          entry({'durationMs': 305596}),
          entry({'durationMs': 307000}),
          entry({'durationMs': 307356}),
          entry({'durationMs': 309999, 'lrc': '[05:09.99]Late cue'}),
        ]),
        player,
        apple,
      );
      expect(await store.installCollection(plan!), isTrue);
      for (final ms in [305000, 305675, 306000, 307999, 309000, 310000]) {
        expect(
          await store.fromCollection(query(ms), player, apple),
          isNull,
          reason: '$ms',
        );
      }
      expect(
        (await store.fromCollection(
          query(305596),
          player,
          apple,
        ))?.document.timed,
        isTrue,
      );
      expect(
        (await store.fromCollection(
          query(307000),
          player,
          apple,
        ))?.document.timed,
        isTrue,
      );
    },
  );

  test(
    'typing an alternate credit only lists recordings for the current session',
    () async {
      final plan = await LyricCollection.prepare(
        collection([
          entry({'artist': '別名', 'album': 'Live'}),
          entry({'title': '別曲', 'artist': '別名', 'album': 'Other song'}),
        ]),
        player,
        apple,
      );
      expect(await store.installCollection(plan!), isTrue);
      final client = _Reply();
      final r = Remote(client, savedLyrics: store)..accept(connected(apple));
      addTearDown(r.dispose);
      await r.requestLyrics(r.lyricViewKey);
      final session = r.lyricSession!;
      expect(r.canSearchCollection, isTrue);
      expect(r.otherEditions, isEmpty);
      final matches = await r.searchCollection(session, recording.title, '別名');
      final row = matches!.single;
      expect(row.album, 'Live');
      expect(r.lyrics?['local'], isNull);
      expect(r.otherEditions, isEmpty);
      expect(
        (await r.previewEdition(session, row))?.document.lines.first.text,
        'First marker',
      );
      expect(await r.searchCollection(session, recording.title, ' '), isNull);
      expect(
        await r.searchCollection(session, recording.title, 'different'),
        isEmpty,
      );
      expect(await r.previewEdition(session, row), isNull);
      final other = (await r.searchCollection(session, '別曲', '別名'))!.single;
      expect(other.album, 'Other song');
      final next = connected(apple);
      next['state'].addAll({
        'title': 'Next',
        'lyricsKey': 'd' * 64,
        'musicLyricsKey': 'e' * 64,
      });
      r.accept(next);
      expect(await r.previewEdition(session, other), isNull);
      expect(await r.searchCollection(session, recording.title, '別名'), isNull);
      expect(client.calls.where((e) => e.$1 == 'lyrics'), hasLength(1));
      expect(await store.count(), 0);
    },
  );

  test(
    'an older collection stays searchable by both names after an upgrade',
    () async {
      final plan = await prepared(apple);
      expect(await store.installCollection(plan), isTrue);
      final fresh = LyricStore(() async => tmp.path);
      final match = await fresh.lookupCollection(recording, player, apple);
      expect(match!.titleSearch, isFalse);
      expect(match.otherCredits, isFalse);
      expect(match.lyrics!.document.lines.first.text, 'First marker');
      expect(
        (await fresh.lookupCollection(
          recording,
          player,
          apple,
          listOnly: true,
        ))!.versions.single.artist,
        recording.artist,
      );
      expect(
        await fresh.lookupCollection(
          recording,
          player,
          apple,
          listOnly: true,
          titleOnly: true,
        ),
        isNull,
      );
    },
  );

  test(
    'title suggestions require a request and stay confined to one player, source and exact title',
    () async {
      final plan = await LyricCollection.prepare(
        collection([
          entry({'artist': '別名', 'album': 'Debut'}),
          entry({'artist': 'Other', 'album': 'Live', 'durationMs': 83000}),
          entry({'title': 'SIGNAL', 'album': 'Wrong case'}),
          entry({'title': 'Signal two', 'album': 'Wrong title'}),
        ]),
        player,
        apple,
      );
      expect(
        await store.installCollection(plan!, includeArtists: true),
        isTrue,
      );
      final fresh = LyricStore(() async => tmp.path);
      final match = await fresh.lookupCollection(recording, player, apple);
      expect(match!.titleSearch, isTrue);
      expect(match.otherCredits, isTrue);
      expect(match.versions, isEmpty);
      expect(match.lyrics, isNull);
      expect(
        await fresh.lookupCollection(recording, player, apple, titleOnly: true),
        isNull,
      );
      expect(
        await fresh.lookupCollection(
          recording,
          player,
          mango,
          titleOnly: true,
          listOnly: true,
        ),
        isNull,
      );
      expect(
        await fresh.lookupCollection(
          recording,
          'f' * 32,
          apple,
          titleOnly: true,
          listOnly: true,
        ),
        isNull,
      );
      final result = await fresh.lookupCollection(
        recording,
        player,
        apple,
        titleOnly: true,
        listOnly: true,
      );
      expect(result!.lyrics, isNull);
      expect(result.versions.map((e) => e.artist), ['別名', 'Other']);
      final row = result.versions.first;
      expect(
        await fresh.lookupCollection(recording, player, apple, version: row),
        isNull,
      );
      const song = SongQuery('Signal', '別名', 'Debut', 58001);
      expect(
        (await fresh.lookupCollection(
          song,
          player,
          apple,
          version: row,
        ))!.lyrics!.document.lines.first.text,
        'First marker',
      );
      final file = tmp.listSync().whereType<File>().singleWhere(
        (e) => e.path.endsWith('.dxlc'),
      );
      final bytes = await file.readAsBytes();
      final n = ByteData.sublistView(bytes).getUint32(0);
      final map = jsonDecode(utf8.decode(bytes.sublist(4, 4 + n)));
      final pos = map['index'][song.storageKey(player, apple)];
      final offset =
          4 + n + (pos[0] as int) + (pos[1] as int) + (pos[4] as int);
      final altered = utf8.encode('改名');
      expect(altered.length, pos[7]);
      bytes.setRange(offset, offset + altered.length, altered);
      await file.writeAsBytes(bytes);
      final rest = await fresh.lookupCollection(
        recording,
        player,
        apple,
        titleOnly: true,
        listOnly: true,
      );
      expect(rest!.versions.map((e) => e.artist), ['Other']);
      expect(await fresh.count(), 0);
    },
  );

  for (final source in [apple, mango]) {
    test(
      '$source only offers different capitals for a deliberate preview',
      () async {
        final plan = await LyricCollection.prepare(
          collection([
            entry({'title': 'SIGNAL'}),
            entry({
              'title': 'signal',
              'artist': 'Other singer',
              'durationMs': 62000,
            }),
            entry({'title': 'Signal (Live)'}),
            entry({'title': 'Signal 2'}),
          ]),
          player,
          source,
        );
        expect(
          await store.installCollection(plan!, includeArtists: true),
          isTrue,
        );
        final match = await store.lookupCollection(recording, player, source);
        expect(match!.lyrics, isNull);
        expect(match.versions, isEmpty);
        expect(match.otherCredits, isFalse);
        expect(match.otherSpellings, isTrue);
        final fresh = LyricStore(() async => tmp.path);
        expect(
          await fresh.lookupCollection(
            recording,
            player,
            source,
            checkCaseVariants: true,
          ),
          isNull,
        );
        final exact = await fresh.lookupCollection(
          recording,
          player,
          source,
          listOnly: true,
          titleOnly: true,
        );
        expect(exact!.versions, isEmpty);
        final choices = await fresh.lookupCollection(
          recording,
          player,
          source,
          listOnly: true,
          titleOnly: true,
          checkCaseVariants: true,
        );
        expect(choices!.lyrics, isNull);
        expect(choices.versions.map((v) => v.title), ['SIGNAL', 'signal']);
        expect(choices.versions.last.artist, 'Other singer');
        final item = choices.versions.first;
        expect(
          await fresh.lookupCollection(
            recording,
            player,
            source,
            version: item,
          ),
          isNull,
        );
        final q = SongQuery(
          item.title,
          item.artist,
          item.album,
          item.durationMs,
        );
        final picked = await fresh.lookupCollection(
          q,
          player,
          source,
          version: item,
        );
        expect(picked!.lyrics!.document.timed, isTrue);
        expect(await fresh.fromCollection(recording, player, source), isNull);
        expect(
          await fresh.lookupCollection(q, 'f' * 32, source, version: item),
          isNull,
        );
        expect(
          await fresh.lookupCollection(
            q,
            player,
            source == mango ? apple : mango,
            version: item,
          ),
          isNull,
        );
        expect(await store.count(), 0);
      },
    );
  }

  test('orders nearest recordings before limiting title suggestions', () async {
    final plan = await LyricCollection.prepare(
      collection([
        for (int i = 0; i < 60; i++)
          entry({
            'artist': 'Singer $i',
            'album': 'Edit $i',
            'durationMs': 117001 - i * 1000,
          }),
      ]),
      player,
      mango,
    );
    expect(await store.installCollection(plan!, includeArtists: true), isTrue);
    final rows = (await store.lookupCollection(
      recording,
      player,
      mango,
      titleOnly: true,
      listOnly: true,
    ))!.versions;
    expect(rows, hasLength(24));
    expect(rows.first.artist, 'Singer 59');
    expect(rows.last.album, 'Edit 36');
    expect(await store.fromCollection(recording, player, mango), isNull);
  });

  for (final source in [apple, mango]) {
    test(
      '$source hints only while the same title lacks an exact recording',
      () async {
        final plan = await LyricCollection.prepare(
          collection([
            entry({'artist': 'Other artist'}),
            entry({'title': 'Exact'}),
            entry({'title': 'Exact', 'artist': 'Another artist'}),
            entry({'title': 'Live', 'album': 'Other album'}),
            entry({'title': 'Live', 'artist': 'Another artist'}),
          ]),
          player,
          source,
        );
        expect(
          await store.installCollection(plan!, includeArtists: true),
          isTrue,
        );
        final reply = _Reply();
        final r = Remote(reply, savedLyrics: store);
        addTearDown(r.dispose);
        Future<void> read(String title) async {
          r.dismissLyrics();
          expect(r.hasTitleMatches, isFalse);
          r.accept(connected(source)..['state']['title'] = title);
          await r.requestLyrics(r.lyricViewKey);
        }

        await read(recording.title);
        expect(r.hasTitleMatches, isTrue);
        expect(r.lyrics, {'code': 'LYRICS_UNAVAILABLE'});
        expect(r.otherEditions, isEmpty);
        final session = r.lyricSession!;
        final result = await r.searchCollection(
          session,
          recording.title,
          '',
          titleOnly: true,
        );
        expect(result!.single.artist, 'Other artist');
        await read('SIGNAL');
        expect(r.hasTitleMatches, isFalse);
        expect(await r.previewEdition(session, result.single), isNull);
        await read('Live');
        expect(r.hasTitleMatches, isFalse);
        expect(r.otherEditions.single.album, 'Other album');
        await read('Exact');
        expect(r.hasTitleMatches, isFalse);
        expect(r.lyrics?['collection'], true);
        reply.result = {'code': 'EXPIRED_ITEM'};
        await read(recording.title);
        expect(r.hasTitleMatches, isFalse);
        expect(r.lyrics, {'code': 'EXPIRED_ITEM'});
        expect(await store.count(), 0);
      },
    );
  }

  test(
    'a missing album allows explicit preview only and a new song cancels it',
    () async {
      final plan = await prepared(apple);
      expect(await store.installCollection(plan, includeArtists: true), isTrue);
      final client = _Reply();
      final event = connected(apple);
      event['state']['album'] = '';
      final r = Remote(client, savedLyrics: store)..accept(event);
      addTearDown(r.dispose);
      await r.requestLyrics(r.lyricViewKey);
      final session = r.lyricSession!;
      expect(r.canSearchCollectionByTitle, isTrue);
      expect(r.lyrics?['local'], isNull);
      final item = r.otherEditions.single;
      expect(
        (await r.previewEdition(session, item))!.document.lines.first.text,
        'First marker',
      );
      final results = await r.searchCollection(
        session,
        recording.title,
        '',
        titleOnly: true,
      );
      expect(results!.single.album, recording.album);
      expect(r.lyrics?['local'], isNull);
      r.accept(connected(mango, epoch: 'b'));
      expect(await r.previewEdition(session, results.single), isNull);
      expect(
        await r.searchCollection(session, recording.title, '', titleOnly: true),
        isNull,
      );
      expect(r.canSearchCollectionByTitle, isFalse);
      expect(await store.count(), 0);
    },
  );

  test('reads just the matching UTF-8 entry after restarting', () async {
    final plan = (await LyricCollection.prepare(
      collection([
        entry({'title': 'Another', 'lrc': '[00:01]測試🌙\n[00:02]確認'}),
        entry({'lrc': '\ufeff[ti:Signal]\n[00:01]合図\n[00:02]完了'}),
      ]),
      player,
      apple,
    ))!;
    expect(plan.count, 2);
    // An interrupted import may leave a staging file. It is never promoted.
    final old = File.fromUri(tmp.uri.resolve('collection-${plan.id}.dxlc.tmp'));
    await old.writeAsString('interrupted');
    expect(await store.installCollection(plan), isTrue);
    expect(await old.readAsString(), 'interrupted');
    final fresh = LyricStore(() async => tmp.path);
    final file = tmp.listSync().whereType<File>().singleWhere(
      (e) => e.path.endsWith('.dxlc'),
    );
    final bytes = await file.readAsBytes();
    final n = ByteData.sublistView(bytes).getUint32(0);
    // Corruption of the other entry's UTF-8 must not affect this one.
    bytes[4 + n + 8] = 255;
    await file.writeAsBytes(bytes);
    const another = SongQuery('Another', 'Test artist', 'Album #1', 58001);
    expect(await fresh.fromCollection(another, player, apple), isNull);
    final word = await fresh.fromCollection(recording, player, apple);
    expect(word!.document.lines.last.text, '完了');
    final index = jsonDecode(utf8.decode(bytes.sublist(4, 4 + n)));
    final key = recording.storageKey(player, apple);
    index['index'][key][0] = 2147483647;
    final header = utf8.encode(jsonEncode(index));
    await file.writeAsBytes([
      ...(ByteData(4)..setUint32(0, header.length)).buffer.asUint8List(),
      ...header,
      ...bytes.skip(4 + n),
    ]);
    expect(await fresh.fromCollection(recording, player, apple), isNull);
  });

  test(
    'a large import does not consume the individual save quota or replace choices',
    () async {
      final plan = await LyricCollection.prepare(
        collection([
          for (var i = 0; i < 4096; i++) entry({'title': 'Recording $i'}),
        ]),
        player,
        apple,
      );
      expect(plan!.count, 4096);
      final key = recording.storageKey(player, apple)!;
      final expected = SavedLyrics(
        LyricDocument.parse('[00:01]Prior choice')!,
        'import',
        offsetMs: 750,
      );
      expect(await store.save(key, expected), isTrue);
      expect(
        await Future.wait([
          store.installCollection(plan),
          store.installCollection(plan),
        ]),
        [true, false],
      );
      expect(await store.count(), 1);
      expect((await store.read(key))!.offsetMs, 750);
      expect(
        (await store.fromCollection(
          const SongQuery('Recording 4095', 'Test artist', 'Album #1', 58001),
          player,
          apple,
        ))!.document.timed,
        isTrue,
      );
      expect(await store.removeCollection(plan.id), isTrue);
      expect(
        (await store.read(key))!.document.lines.first.text,
        'Prior choice',
      );
      expect(await store.installCollection(plan), isTrue);
      expect(await store.clear(), isTrue);
      expect(await store.collectionCount(plan.id), 4096);
    },
  );
  test(
    'alternate editions are local previews, never an automatic save or lookup',
    () async {
      final m = await LyricCollection.prepare(
        collection([
          entry({
            'album': 'Long',
            'durationMs': 67000,
            'lrc': '[00:01]Concert',
          }),
          entry({'album': 'Close', 'durationMs': 58002}),
          entry({'album': 'Wrong singer', 'artist': 'Other'}),
          entry({'album': 'Another song', 'title': 'Different'}),
        ]),
        player,
        apple,
      );
      expect(await store.installCollection(m!), isTrue);
      final hit = await store.lookupCollection(recording, player, apple);
      expect(hit!.lyrics, isNull);
      expect(hit.versions.map((v) => v.album), ['Close', 'Long']);
      final first = hit.versions.last;
      expect(
        await store.lookupCollection(recording, player, mango, version: first),
        isNull,
      );
      expect(
        await store.lookupCollection(
          recording,
          'e' * 32,
          apple,
          version: first,
        ),
        isNull,
      );
      expect(
        await store.lookupCollection(
          const SongQuery('Other', 'Test artist', 'Album #1', 58001),
          player,
          apple,
          version: first,
        ),
        isNull,
      );
      expect(
        (await store.lookupCollection(
          recording,
          player,
          apple,
          version: first,
        ))!.lyrics!.document.lines.first.text,
        'Concert',
      );
      expect(await store.count(), 0);
      expect(await store.removeCollection(m.id), isTrue);
      final replacement = await LyricCollection.prepare(
        collection([
          entry({
            'album': 'Long',
            'durationMs': 67000,
            'lrc': '[00:01]New lyrics',
          }),
        ]),
        player,
        apple,
      );
      expect(await store.installCollection(replacement!), isTrue);
      expect(
        await store.lookupCollection(recording, player, apple, version: first),
        isNull,
      );
      final next = await store.lookupCollection(recording, player, apple);
      expect(next!.versions.single.album, 'Long');
    },
  );

  test(
    'caps the version picker and rechecks the reader before opening a preview',
    () async {
      final batch = await LyricCollection.prepare(
        collection([
          for (var i = 0; i < 50; i++) entry({'album': 'Show $i'}),
        ]),
        player,
        mango,
      );
      await store.installCollection(batch!);
      final client = _Reply();
      final r = Remote(client, savedLyrics: store)..accept(connected(mango));
      addTearDown(r.dispose);
      await r.requestLyrics(r.lyricViewKey);
      final session = r.lyricSession!;
      expect(r.otherEditions.length, 24);
      final choice = r.otherEditions.first;
      expect(await r.previewEdition(Object(), choice), isNull);
      final read = r.previewEdition(session, choice);
      r.accept(connected(mango)..['state']['title'] = 'Changed');
      expect(await read, isNull);
      expect(r.otherEditions, isEmpty);
      expect(client.calls.where((e) => e.$1 == 'lyrics'), hasLength(1));
    },
  );
  test(
    'a priority change rechecks the grant and ignores incomplete or corrupted preferences',
    () async {
      final plan = await prepared(mango);
      expect(await store.installCollection(plan), isTrue);
      final id = plan.id;
      expect(
        await store.setCollectionFirst(id, true, active: () => false),
        isFalse,
      );
      expect(await store.collectionFirst(id), isFalse);
      expect(await store.setCollectionFirst(id, true), isTrue);
      expect(
        await store.setCollectionFirst(id, false, active: () => false),
        isFalse,
      );
      expect(await store.collectionFirst(id), isTrue);
      final marker = tmp.listSync().whereType<File>().singleWhere(
        (f) => f.path.endsWith('.dxlc-order'),
      );
      for (final bytes in [
        utf8.encode(id.substring(0, 60)),
        List.filled(64, 255),
        utf8.encode('f' * 64),
      ]) {
        await marker.writeAsBytes(bytes);
        expect(await store.collectionFirst(id), isFalse);
        expect(await store.setCollectionFirst(id, true), isTrue);
      }
      final file = tmp.listSync().whereType<File>().singleWhere(
        (f) => f.path.endsWith('.dxlc'),
      );
      await file.writeAsString('unreadable');
      expect(await store.setCollectionFirst(id, true), isFalse);
      final bridge = _Reply()
        ..result = {
          'key': 'b' * 64,
          'format': 'music-lrc',
          'excerpt': false,
          'text': '[00:01]From the player',
        };
      final remote = Remote(bridge, savedLyrics: store)
        ..accept(connected(mango));
      addTearDown(remote.dispose);
      await remote.requestLyrics(remote.lyricViewKey);
      expect(
        (remote.lyrics!['local'] as SavedLyrics).document.lines.first.text,
        'From the player',
      );
      expect(await store.removeCollection(id), isTrue);
      expect(tmp.listSync(), isEmpty);
    },
  );

  test(
    'an explicit Apple panel request never becomes a preferred collection read',
    () async {
      final plan = await prepared(apple);
      expect(await store.installCollection(plan), isTrue);
      expect(await store.setCollectionFirst(plan.id, true), isTrue);
      final bridge = _Reply();
      final current = connected(apple);
      final r = Remote(bridge, savedLyrics: store)..accept(current);
      addTearDown(r.dispose);
      expect(r.panelLyricsKey, isNotEmpty);
      await r.requestLyrics(r.panelLyricsKey, panelOnly: true);
      expect(bridge.calls.where((c) => c.$1 == 'lyrics').single.$2, {
        'key': r.panelLyricsKey,
      });
      expect(r.lyrics?['collection'], isNull);
    },
  );

  for (final source in [mango, apple]) {
    test(
      '$source prefers an exact collection copy only by choice, even after restart',
      () async {
        final plan = await prepared(source);
        expect(await store.setCollectionFirst(plan.id, true), isFalse);
        expect(await store.installCollection(plan), isTrue);
        expect(await store.collectionFirst(plan.id), isFalse);
        expect(await store.setCollectionFirst(plan.id, true), isTrue);
        final fresh = LyricStore(() async => tmp.path);
        expect(await fresh.collectionFirst(plan.id), isTrue);
        expect(await fresh.collectionFirst('broken'), isFalse);
        expect(
          await fresh.collectionFirst(
            LyricCollection.identity('e' * 32, source)!,
          ),
          isFalse,
        );
        expect(
          await fresh.collectionFirst(
            LyricCollection.identity(player, source == mango ? apple : mango)!,
          ),
          isFalse,
        );
        final reply = _Reply()
          ..result = {
            'key': 'b' * 64,
            'format': 'music-lrc',
            'excerpt': false,
            'text': '[00:01]Short player file',
          };
        final r = Remote(reply, savedLyrics: fresh)..accept(connected(source));
        addTearDown(r.dispose);
        Future<String> read() async {
          r.dismissLyrics();
          await r.requestLyrics(r.lyricViewKey, following: true);
          return ((r.lyrics!['local'] ?? r.lyrics!['saved']) as SavedLyrics)
              .document
              .lines
              .first
              .text;
        }

        expect(await read(), 'First marker');
        expect(r.lyrics?['collection'], true);
        expect(reply.calls.where((v) => v.$1 == 'lyrics'), isEmpty);
        for (final patch in [
          {'title': 'Other song'},
          {'album': 'Live'},
          {'artist': 'Another artist'},
          {'duration': 58000},
          {'duration': 58002},
        ]) {
          final track = connected(source);
          track['state'].addAll(patch);
          r.accept(track);
          expect(await read(), 'Short player file');
          expect(r.lyrics?['collection'], isNull);
          expect(r.otherEditions, isEmpty);
        }
        expect(reply.calls.where((v) => v.$1 == 'lyrics'), hasLength(5));
        r.accept(connected(source));
        expect(
          await fresh.save(
            r.lyricStorageKey!,
            SavedLyrics(LyricDocument.parse('Hand picked')!, 'import'),
          ),
          isTrue,
        );
        expect(await read(), 'Hand picked');
        expect(await fresh.clear(), isTrue);
        expect(await read(), 'First marker');
        expect(await fresh.setCollectionFirst(plan.id, false), isTrue);
        expect(await read(), 'Short player file');
        expect(await fresh.setCollectionFirst(plan.id, true), isTrue);
        expect(await fresh.removeCollection(plan.id), isTrue);
        expect(tmp.listSync(), isEmpty);
        expect(await fresh.installCollection(plan), isTrue);
        expect(await fresh.collectionFirst(plan.id), isFalse);
        expect(await read(), 'Short player file');
      },
    );
    test(
      '$source phone-first cannot suppress a source error for another album',
      () async {
        final plan = await prepared(source);
        expect(
          await store.installCollection(plan, includeArtists: true),
          isTrue,
        );
        expect(await store.setCollectionFirst(plan.id, true), isTrue);
        final reply = _Reply()..result = {'code': 'EXPIRED_ITEM'};
        final r = Remote(reply, savedLyrics: store)
          ..accept(connected(source)..['state']['album'] = 'Other album');
        addTearDown(r.dispose);
        await r.requestLyrics(r.lyricViewKey);
        expect(r.lyrics, {'code': 'EXPIRED_ITEM'});
        expect(r.otherEditions, isEmpty);
        expect(r.canSearchCollection, isFalse);
        r.dismissLyrics();
        reply.result = {'code': 'LYRICS_UNAVAILABLE'};
        await r.requestLyrics(r.lyricViewKey);
        expect(r.otherEditions.single.album, recording.album);
        expect(r.lyrics?['collection'], isNull);
        expect(reply.calls.where((v) => v.$1 == 'lyrics'), hasLength(2));
      },
    );
    test(
      '$source uses only exact offline matches with no automatic panel or internet access',
      () async {
        final plan = await prepared(source);
        expect(await store.installCollection(plan), isTrue);
        final reply = _Reply();
        final r = Remote(reply, savedLyrics: store)..accept(connected(source));
        addTearDown(r.dispose);
        Future<void> read() async {
          r.dismissLyrics();
          await r.requestLyrics(r.lyricViewKey, following: true);
        }

        await read();
        expect(r.lyrics?['collection'], true);
        expect((r.lyrics!['local'] as SavedLyrics).document.timed, isTrue);
        expect(reply.calls.where((e) => e.$1 == 'lyrics').single.$2, {
          'key': 'b' * 64,
          'musicFile': true,
        });
        reply.result = {'code': 'EXPIRED_ITEM'};
        await read();
        expect(r.lyrics, {'code': 'EXPIRED_ITEM'});
        reply.result = {
          'key': 'b' * 64,
          'format': 'music-lrc',
          'excerpt': false,
          'text': '[00:01]Player copy',
        };
        await read();
        expect(r.lyrics?['collection'], isNull);
        expect(
          (r.lyrics!['local'] as SavedLyrics).document.lines.first.text,
          'Player copy',
        );
        r.accept(connected(source, access: false));
        await read();
        expect(r.lyrics?['collection'], true);
        expect(
          await store.save(
            r.lyricStorageKey!,
            SavedLyrics(LyricDocument.parse('Chosen text')!, 'import'),
          ),
          isTrue,
        );
        await read();
        expect(r.lyrics?['local'], isNull);
        expect(
          (r.lyrics!['saved'] as SavedLyrics).document.lines.first.text,
          'Chosen text',
        );
        expect(reply.calls.where((e) => e.$1 == 'lyrics').length, 3);
      },
    );
    test(
      '$source discards delayed previews when the reader or song changes',
      () async {
        final plan = await prepared(source);
        final gate = Completer<String?>();
        final waiting = Completer<void>();
        var hold = false;
        final delayed = LyricStore(() async {
          if (!hold) return tmp.path;
          if (!waiting.isCompleted) waiting.complete();
          return gate.future;
        });
        final reply = _Reply()
          ..result = {
            'key': 'b' * 64,
            'format': 'music-lrc',
            'excerpt': false,
            'text': '[00:01]Player marker',
          };
        final r = Remote(reply, savedLyrics: delayed)
          ..accept(connected(source));
        addTearDown(r.dispose);
        await r.requestLyrics(r.lyricViewKey);
        expect(r.canCompareCollection, isFalse);
        final old = r.lyricSession!;
        expect(await r.compareCollection(old), isNull);
        r.dismissLyrics();
        expect(await store.installCollection(plan), isTrue);
        await r.requestLyrics(r.lyricViewKey);
        final session = r.lyricSession!;
        expect(r.canCompareCollection, isTrue);
        expect(await r.compareCollection(old), isNull);
        final copy = await r.compareCollection(session);
        expect(copy?.document.lines.first.text, 'First marker');
        expect(
          (r.lyrics!['local'] as SavedLyrics).document.lines.first.text,
          'Player marker',
        );
        expect(await store.count(), 0);
        hold = true;
        final pending = r.compareCollection(session);
        await waiting.future;
        r.accept(connected(source)..['state']['title'] = 'Another');
        gate.complete(tmp.path);
        expect(await pending, isNull);
        expect(r.canCompareCollection, isFalse);
        expect(await r.compareCollection(session), isNull);
        expect(reply.calls.where((c) => c.$1 == 'lyrics'), hasLength(2));
      },
    );

    test(
      '$source only compares a saved copy tied to the precise recording',
      () async {
        final plan = await prepared(source);
        expect(await store.installCollection(plan), isTrue);
        expect(
          await store.save(
            recording.storageKey(player, source)!,
            SavedLyrics(
              LyricDocument.parse('My chosen text')!,
              'import',
              offsetMs: 375,
            ),
          ),
          isTrue,
        );
        final reply = _Reply();
        final r = Remote(reply, savedLyrics: store)..accept(connected(source));
        addTearDown(r.dispose);
        await r.requestLyrics(r.lyricViewKey);
        final original = r.lyrics;
        expect(r.canCompareCollection, isTrue);
        expect(
          (await r.compareCollection(
            r.lyricSession!,
          ))?.document.lines.first.text,
          'First marker',
        );
        expect(r.lyrics, same(original));
        expect((r.lyrics?['saved'] as SavedLyrics).offsetMs, 375);
        expect(reply.calls.where((c) => c.$1 == 'lyrics'), isEmpty);
        r.dismissLyrics();
        r.accept(connected(source)..['state']['duration'] = 58000);
        await r.requestLyrics(r.lyricViewKey);
        if (source == apple) {
          expect(r.lyrics?['saved'], isA<SavedLyrics>());
        }
        expect(r.canCompareCollection, isFalse);
        expect(await r.compareCollection(r.lyricSession!), isNull);
        expect(await store.count(), 1);
      },
    );

    test('$source discards a delayed collection after a song change', () async {
      final plan = await prepared(source);
      await store.installCollection(plan);
      final gate = Completer<String?>();
      final waiting = Completer<void>();
      final delayed = LyricStore(() async {
        if (!waiting.isCompleted) waiting.complete();
        return gate.future;
      });
      final r = Remote(_Reply(), savedLyrics: delayed)
        ..accept(connected(source, access: false));
      addTearDown(r.dispose);
      final pending = r.requestLyrics(r.lyricViewKey);
      await waiting.future;
      r.accept(
        connected(source, access: false)..['state']['title'] = 'Another',
      );
      gate.complete(tmp.path);
      await pending;
      expect(r.lyrics, isNull);
    });
  }
}
