import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dx340_phone/choose_cover.dart' show preparePersonalCover;
import 'package:dx340_phone/remote.dart';
import 'package:flutter_test/flutter_test.dart';
import 'apple_library_test.dart' show apple, frame;
import 'cover_store_test.dart'
    show hash, encoded, jpg, other, player, digest, variant;
import 'continuous_library_test.dart' show assisted;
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

class _ProtectedPhone extends _Disk implements NativeBridge {
  _ProtectedPhone(super.directory);
  final locked = Completer<String?>();
  bool unlocked = false;
  int attempts = 0;
  @override
  Future<dynamic> call(String method, [Json args = const {}]) {
    if (method == 'previousCoverDirectory') return Future.value(null);
    if (method == 'privacyDirectory') {
      return Future.value(unlocked ? '${directory.path}/privacy' : null);
    }
    if (method == 'coverCacheDirectory') {
      attempts++;
      if (!unlocked) return locked.future;
    }
    return super.call(method, args);
  }
}

void main() {
  late _Disk disk;
  setUp(() async {
    disk = _Disk(await Directory.systemTemp.createTemp('dx-apple-restart-'));
    addTearDown(() => disk.directory.delete(recursive: true));
  });

  Future<Remote> boot() async {
    final remote = Remote(disk);
    addTearDown(() async {
      remote.dispose();
      await remote.covers.settled;
    });
    await remote.covers.start();
    return remote;
  }

  for (final pending in [false, true]) {
    test(
      'unlock restores an Apple playlist without browsing, lookup pending=$pending',
      () async {
        final seed = await boot();
        seed.covers.accept(player, hash, encoded);
        await seed.covers.settled;
        expect(seed.covers.savedCount, 1);
        final phone = _ProtectedPhone(disk.directory);
        final r = Remote(phone);
        addTearDown(() async {
          r.dispose();
          await r.covers.settled;
        });
        await r.start();
        r.setForeground(false);
        r.accept(apple(frame: frame(reference: true)));
        final original = r.covers.start();
        if (!pending) {
          phone.locked.complete(null);
          await original;
          await r.covers.settled;
        }
        expect(r.thumbnail(r.libraryRows.first), isNull);
        final available = Completer<void>();
        r.addListener(() {
          if (!available.isCompleted &&
              r.thumbnail(r.libraryRows.first) != null) {
            available.complete();
          }
        });
        final attempts = phone.attempts;
        phone.unlocked = true;
        r.setForeground(true);
        if (pending) phone.locked.complete(null);
        await available.future.timeout(const Duration(seconds: 5));
        expect(r.thumbnail(r.libraryRows.first), jpg);
        expect(phone.attempts, attempts + 1);
        r.setForeground(false);
        r.setForeground(true);
        await r.covers.settled;
        expect(phone.attempts, attempts + 1);
        expect(phone.calls.map((c) => c.$1), ['snapshot']);
        r.accept(apple(frame: frame(reference: true), scope: other));
        expect(r.thumbnail(r.libraryRows.first), isNull);
      },
    );
  }

  test(
    'a late playlist header fills its own open collection without reopening',
    () async {
      final remote = await boot();
      final parent = frame(revision: 'parent', count: 3)
        ..['scopeSource'] = Remote.appleMusic
        ..['scopeEpoch'] = 'live-${Remote.appleMusic}';
      remote.accept(apple(frame: parent));
      await remote.enterTab(1);
      disk.calls.clear();
      await remote.activateRow(
        remote.listIdentity!,
        0,
        remote.libraryRows.first,
      );
      final detail = frame(revision: 'late-header', count: 5, section: '')
        ..['scopeSource'] = Remote.appleMusic
        ..['scopeEpoch'] = 'live-${Remote.appleMusic}'
        ..['requestedParent'] = disk.calls.single.$2['parent']
        ..['collectionId'] = 'test-header'
        ..['thumbKey'] = hash;
      disk.calls.clear();
      remote.accept(apple(frame: detail));
      final identity = remote.listIdentity;
      expect(remote.collectionCover, isNull);
      remote.accept(apple(frame: {...detail, 'thumb': encoded}));
      expect(remote.collectionCover, jpg);
      expect(remote.listIdentity, same(identity));
      expect(disk.calls, isEmpty);
    },
  );

  for (final variation in [
    'direct',
    'two steps',
    'already stored',
    'rows first',
    'clear',
    'conflicting row',
    'renamed',
    'other collection',
    'other epoch',
    'other header',
    'wrong order',
    'unauthorized',
    'reads disabled',
    'no album ID',
    'bad data',
  ]) {
    test('an initially absent Apple header respects $variation', () async {
      final remote = await boot();
      if (variation == 'already stored') {
        remote.covers.accept(player, hash, encoded);
        await remote.covers.settled;
      }
      final parent = frame(revision: 'parent', count: 3)
        ..['scopeSource'] = Remote.appleMusic
        ..['scopeEpoch'] = 'live-${Remote.appleMusic}';
      remote.accept(apple(frame: parent));
      await remote.enterTab(1);
      disk.calls.clear();
      await remote.activateRow(
        remote.listIdentity!,
        0,
        remote.libraryRows.first,
      );
      final id = disk.calls.single.$2['parent'];
      Json detail() => frame(revision: 'opened', count: 4, section: '')
        ..['scopeSource'] = Remote.appleMusic
        ..['scopeEpoch'] = 'live-${Remote.appleMusic}'
        ..['requestedParent'] = id
        ..['collectionId'] = variation == 'no album ID' ? '' : 'albumA';
      final first = detail();
      final late = detail()..addAll({'thumbKey': hash, 'thumb': encoded});
      if (variation == 'rows first') {
        first['items'][2]['thumbKey'] = digest(variant(33));
        late['items'][2]['thumbKey'] = digest(variant(33));
      }
      disk.calls.clear();
      remote.accept(apple(frame: first));
      final list = remote.listIdentity;
      expect(remote.collectionCover, isNull);
      switch (variation) {
        case 'two steps':
          remote.accept(apple(frame: detail()..['thumbKey'] = hash));
          expect(remote.collectionCover, isNull);
        case 'already stored':
          late.remove('thumb');
        case 'rows first':
          final page = detail();
          page['items'][2].addAll({
            'thumbKey': digest(variant(33)),
            'thumb': base64Encode(variant(33)),
          });
          remote.accept(apple(frame: page));
          expect(remote.thumbnail(remote.libraryRows[2]), variant(33));
        case 'clear':
          await remote.clearCovers();
        case 'conflicting row':
          late['items'][0]['thumbKey'] = hash;
        case 'renamed':
          late['items'][1]['title'] = 'Changed';
        case 'other collection':
          late['collectionId'] = 'albumB';
        case 'other epoch':
          late['scopeEpoch'] = 'other';
        case 'other header':
          remote.accept(
            apple(frame: detail()..['thumbKey'] = digest(variant(4))),
          );
        case 'wrong order':
          late['items'] = (late['items'] as List).reversed.toList();
        case 'bad data':
          late['thumb'] = base64Encode(variant(44));
      }
      remote.accept(
        apple(
          frame: late,
          authorized: variation != 'unauthorized',
          covers: variation != 'reads disabled',
        ),
      );
      if (const {
        'direct',
        'two steps',
        'already stored',
        'rows first',
      }.contains(variation)) {
        expect(remote.collectionCover, jpg);
        expect(remote.listIdentity, same(list));
        expect(remote.thumbnail(remote.libraryRows.first), isNull);
        await remote.covers.settled;
        final again = await boot();
        again.accept(apple(frame: parent));
        expect(again.thumbnail(again.libraryRows.first), jpg);
      } else {
        expect(remote.collectionCover, isNull);
        expect(remote.covers.lookup(player, hash), isNull);
      }
      expect(disk.calls, isEmpty);
    });
  }

  for (final section in ['Songs', 'Playlists', 'Albums', 'Artists']) {
    Json sample(String revision, {int? position, bool images = false}) {
      final page = frame(revision: revision, section: section, count: 4)
        ..['scopeSource'] = Remote.appleMusic
        ..['scopeEpoch'] = 'live-${Remote.appleMusic}'
        ..['appleSongSearch'] = section == 'Songs';
      final rows = page['items'] as List;
      for (final (i, row) in rows.indexed) {
        row['title'] = 'Private title $i';
        if (position == null) {
          row.remove('position');
        } else {
          row['position'] = position + i;
        }
      }
      if (images) {
        rows[0]['thumbKey'] = hash;
        rows[2].addAll({'thumbKey': hash, 'thumb': encoded});
      }
      return page;
    }

    test(
      '$section completes the same page when bytes arrive after references',
      () async {
        final r = await boot();
        final pending = sample('delayed', images: true);
        pending['items'][2].remove('thumb');
        r.accept(apple(frame: pending));
        final location = r.listIdentity;
        expect(r.thumbnail(r.libraryRows[0]), isNull);
        expect(r.thumbnail(r.libraryRows[2]), isNull);
        r.accept(apple(frame: sample('delayed', images: true)));
        expect(r.listIdentity, same(location));
        for (final index in [0, 2]) {
          expect(r.thumbnail(r.libraryRows[index]), jpg);
        }
        expect(r.thumbnail(r.libraryRows[1]), isNull);
        await r.covers.settled;
        final fresh = await boot();
        fresh.accept(apple(frame: sample('next')));
        for (final index in [0, 2]) {
          expect(fresh.thumbnail(fresh.libraryRows[index]), jpg);
        }
        expect(disk.calls, isEmpty);
      },
    );

    test(
      '$section late payloads respect clear, identity and the exact sequence',
      () async {
        for (final change in [
          'clear',
          'reordered',
          'different key',
          'wrong bytes',
          'invalid',
          'scope',
          'disabled',
          'other row',
        ]) {
          final r = Remote(FakeBridge());
          addTearDown(r.dispose);
          final pending = sample('bound', images: true);
          pending['items'][2].remove('thumb');
          r.accept(apple(frame: pending));
          final next = sample('bound', images: true);
          switch (change) {
            case 'clear':
              await r.clearCovers();
            case 'reordered':
              next['items'] = (next['items'] as List).reversed.toList();
            case 'different key':
              next['items'][2]['thumbKey'] = digest(variant(12));
            case 'wrong bytes':
              next['items'][2]['thumb'] = base64Encode(variant(32));
            case 'invalid':
              next['invalidated'] = true;
            case 'scope':
              next['scopeEpoch'] = 'other';
            case 'disabled':
              break;
            case 'other row':
              next['items'][1]['thumbKey'] = hash;
          }
          r.accept(apple(frame: next, covers: change != 'disabled'));
          expect(r.covers.length, 0, reason: change);
        }
      },
    );

    test(
      '$section saves exact display slots, never controls or labels',
      () async {
        final first = await boot();
        first.accept(
          apple(frame: sample('numbered', position: 2, images: true)),
        );
        await first.covers.settled;
        expect(first.covers.savedCount, 1);
        final metadata = File.fromUri(
          disk.directory.uri.resolve('cover-views-v1.json'),
        );
        final json = await metadata.readAsString();
        for (final label in [
          'Private title',
          'Artist',
          'ui:',
          'numbered',
          player,
          section,
        ]) {
          expect(json, isNot(contains(label)));
        }
        for (final variation in [
          'same',
          'moved',
          'renamed',
          'partial',
          'new player',
          'same again',
        ]) {
          final second = await boot();
          final missing = sample('missing');
          final rows = missing['items'] as List;
          if (variation == 'moved') {
            final swap = rows[0];
            rows[0] = rows[1];
            rows[1] = swap;
          }
          if (variation == 'renamed') rows[1]['title'] = 'Unrelated';
          if (variation == 'partial') rows[1]['position'] = 3;
          second.accept(
            apple(
              frame: missing,
              scope: variation == 'new player' ? other : player,
            ),
          );
          final visible = second.libraryRows;
          expect(
            second.thumbnail(visible.first),
            variation.startsWith('same') ? jpg : null,
          );
          expect(
            second.thumbnail(visible[2]),
            variation.startsWith('same') ? jpg : null,
          );
          expect(second.thumbnail(visible.last), isNull);
          expect(visible.first['position'], isNull);
        }
        expect(disk.calls, isEmpty);
        final current = await boot();
        await current.clearCovers();
        expect(disk.directory.listSync(), isEmpty);
      },
    );

    test('$section stays offline when neither visit has numbers', () async {
      final first = await boot();
      first.accept(apple(frame: sample('without-numbers', images: true)));
      await first.covers.settled;
      expect(first.covers.savedCount, 1);
      for (final variant in [
        'same',
        'changed',
        'duplicate',
        'moved',
        'other player',
        'not the beginning',
        'partial',
        'new art',
        'new search',
        'same again',
      ]) {
        final remote = await boot();
        final next = sample('return-$variant');
        final rows = next['items'] as List;
        if (variant == 'moved') rows.add(rows.removeAt(1));
        if (variant == 'changed') rows[1]['subtitle'] = 'Other artist';
        if (variant == 'duplicate') rows[1]['rowKey'] = rows[2]['rowKey'];
        if (variant == 'partial') rows.last['position'] = 4;
        if (variant == 'not the beginning') next['previousId'] = 'ui:prev';
        if (variant == 'new art') rows[0]['thumbKey'] = 'a' * 64;
        if (variant == 'new search') next['appleSongQuery'] = 'search';
        remote.accept(
          apple(frame: next, scope: variant == 'other player' ? other : player),
        );
        final item = remote.libraryRows.first;
        expect(
          remote.thumbnail(item),
          variant.startsWith('same') ? jpg : null,
          reason: variant,
        );
        expect(remote.thumbnail({...item, 'id': 'forged'}), isNull);
        expect(item['position'], isNull);
        expect(remote.missingLibraryCovers, 0);
      }
      expect(disk.calls, isEmpty);
      await first.clearCovers();
      final cleared = await boot();
      cleared.accept(apple(frame: sample('cleared')));
      expect(cleared.thumbnail(cleared.libraryRows.first), isNull);
    });

    test(
      '$section personal cover follows the same view when positions return',
      () async {
        Future<Remote> open(Json page, {String? scope}) async {
          final r = await boot();
          r.accept(apple(frame: page, scope: scope));
          await r.enterTab(1);
          disk.calls.clear();
          return r;
        }

        final saved = await open(sample('unknown'));
        final original = saved.personalTarget(saved.libraryRows[1])!;
        final image = (await preparePersonalCover(jpg))!;
        expect(await saved.setPersonalCover(original, image), isTrue);
        await saved.covers.settled;

        final movedPage = sample('different', position: 3);
        movedPage['items'][2]['title'] = 'Changed neighbor';
        final moved = await open(movedPage);
        expect(moved.thumbnail(moved.libraryRows[1]), isNull);
        final foreign = await open(sample('other', position: 3), scope: other);
        expect(foreign.thumbnail(foreign.libraryRows[1]), isNull);
        final same = await open(sample('numbered', position: 3));
        expect(same.thumbnail(same.libraryRows[1]), image);
        expect(same.thumbnail(same.libraryRows[0]), isNull);
        expect(same.thumbnail(same.libraryRows[2]), isNull);
        expect(same.personalTarget(same.libraryRows[1])!.current, image);
        expect(same.covers.known(player), isEmpty);
        expect(disk.calls, isEmpty);
        await same.covers.settled;

        final back = await open(sample('new'));
        expect(back.thumbnail(back.libraryRows[1]), image);
        final target = back.personalTarget(back.libraryRows[1])!;
        expect(await back.setPersonalCover(target, null), isTrue);
        expect(back.thumbnail(back.libraryRows[1]), isNull);
        expect(back.covers.personalCount, 0);
        await back.covers.settled;
        final cleaned = await open(sample('fresh', position: 3));
        expect(cleaned.thumbnail(cleaned.libraryRows[1]), isNull);
        expect(cleaned.covers.personalCount, 0);
        expect(disk.calls, isEmpty);
      },
    );

    test('$section rejects position conflicts for personal covers', () async {
      Future<Remote> open(Json page) async {
        final r = await boot();
        r.accept(apple(frame: page));
        await r.enterTab(1);
        await r.covers.settled;
        disk.calls.clear();
        return r;
      }

      final first = await open(sample('first'));
      final saved = first.personalTarget(first.libraryRows.first)!;
      final image = (await preparePersonalCover(jpg))!;
      expect(await first.setPersonalCover(saved, image), isTrue);
      await first.covers.settled;
      final partial = sample('partial')..['items'][0]['position'] = 0;
      final missing = await open(partial);
      expect(missing.thumbnail(missing.libraryRows.first), isNull);
      final malformed = sample('reference', position: 0)
        ..['items'][0]['thumbKey'] = 'bad';
      final invalid = await open(malformed);
      expect(invalid.thumbnail(invalid.libraryRows.first), isNull);
      expect(invalid.personalTarget(invalid.libraryRows.first), isNull);
      final same = await open(sample('same', position: 0));
      expect(same.thumbnail(same.libraryRows.first), image);
      final shifted = await open(sample('shift', position: 2));
      expect(shifted.thumbnail(shifted.libraryRows.first), isNull);
      final back = await open(sample('back'));
      expect(back.thumbnail(back.libraryRows.first), isNull);
      expect(back.personalTarget(back.libraryRows.first), isNull);
      expect(back.covers.personalCount, 1);
      expect(disk.calls, isEmpty);
    });

    test(
      '$section restores a first personal image after numbers disappear',
      () async {
        final first = await boot();
        first.accept(apple(frame: sample('numbered', position: 4)));
        await first.enterTab(1);
        await first.covers.settled;
        expect(disk.directory.listSync(), isEmpty);
        final image = (await preparePersonalCover(jpg))!;
        final target = first.personalTarget(first.libraryRows[2])!;
        expect(await first.setPersonalCover(target, image), isTrue);
        await first.covers.settled;
        final again = await boot();
        again.accept(apple(frame: sample('missing')));
        expect(again.thumbnail(again.libraryRows[2]), image);
        expect(again.thumbnail(again.libraryRows[1]), isNull);
        expect(again.covers.known(player), isEmpty);
        expect(again.covers.personalCount, 1);
        await again.clearCovers();
        expect(disk.directory.listSync(), isEmpty);
      },
    );

    test('$section prefers live art to a restored personal cover', () async {
      final initial = await boot();
      initial.accept(apple(frame: sample('no-number')));
      await initial.enterTab(1);
      final target = initial.personalTarget(initial.libraryRows.first)!;
      final image = (await preparePersonalCover(jpg))!;
      expect(await initial.setPersonalCover(target, image), isTrue);
      await initial.covers.settled;
      final r = await boot();
      r.accept(apple(frame: sample('fresh', position: 2, images: true)));
      await r.enterTab(1);
      expect(r.thumbnail(r.libraryRows.first), jpg);
      expect(r.personalTarget(r.libraryRows.first), isNull);
      expect(r.covers.personalCount, 1);
    });

    test('$section keeps the first image when row numbers return', () async {
      final first = await boot();
      first.accept(apple(frame: sample('original', images: true)));
      await first.covers.settled;
      for (final variant in ['changed', 'different scope', 'same', 'again']) {
        final numbered = await boot();
        final next = sample('numbered-$variant', position: 3);
        if (variant == 'changed') next['items'][1]['title'] = 'Other title';
        numbered.accept(
          apple(
            frame: next,
            scope: variant == 'different scope' ? other : player,
          ),
        );
        final same = variant == 'same' || variant == 'again';
        expect(
          numbered.thumbnail(numbered.libraryRows[2]),
          same ? jpg : null,
          reason: variant,
        );
        expect(numbered.thumbnail(numbered.libraryRows.last), isNull);
        await numbered.covers.settled;
      }
      final missing = await boot();
      missing.accept(apple(frame: sample('missing')));
      expect(missing.thumbnail(missing.libraryRows.first), jpg);
      final shifted = await boot();
      shifted.accept(apple(frame: sample('shifted', position: 5)));
      expect(shifted.thumbnail(shifted.libraryRows.first), isNull);
      await shifted.covers.settled;
      final conflict = await boot();
      conflict.accept(apple(frame: sample('conflict')));
      expect(conflict.thumbnail(conflict.libraryRows.first), isNull);
      expect(disk.calls, isEmpty);
    });

    test('$section retires conflicting positions across restarts', () async {
      final first = await boot();
      first.accept(apple(frame: sample('original', position: 2, images: true)));
      await first.covers.settled;
      final conflict = await boot();
      conflict.accept(apple(frame: sample('different', position: 17)));
      await conflict.covers.settled;
      final next = await boot();
      next.accept(apple(frame: sample('missing')));
      expect(next.thumbnail(next.libraryRows.first), isNull);
      expect(next.covers.savedCount, 1);
    });
  }

  for (final section in ['Songs', 'Playlists', 'Albums', 'Artists', '']) {
    test(
      'deep covers on unnumbered pages survive a restart ($section)',
      () async {
        Future<Remote> open(String run) async {
          final remote = await boot();
          disk.calls.clear();
          final detail = section.isEmpty;
          String? parent;
          if (detail) {
            final playlists = frame(revision: 'list-$run', count: 3)
              ..['scopeSource'] = Remote.appleMusic
              ..['scopeEpoch'] = 'live-${Remote.appleMusic}';
            remote.accept(apple(frame: playlists));
            await remote.enterTab(1);
            await remote.activateRow(
              remote.listIdentity!,
              0,
              remote.libraryRows.first,
            );
            parent = disk.calls.single.$2['parent'] as String;
          }
          final folders = !detail && section != 'Songs';
          final sample = frame(section: section, count: 5, end: false);
          final prefix = run == 'moved' ? 9 : 0;
          for (var i = 0; i < 3; i++) {
            final rows =
                assisted(
                    '$run-$i',
                    i,
                    [
                      if (i == 0) prefix,
                      if (i != 0 && !(i == 1 && run == 'gap')) 4 * i,
                      for (var j = 1; j <= 4; j++) 4 * i + j,
                    ],
                    from: i == 0 ? parent : 'ui:$run-${i - 1}:scroll',
                    collection: 'detail-$run',
                    positions: false,
                    folders: folders,
                    end: i == 2,
                  )
                  ..['title'] = sample['title']
                  ..['appleLayout'] = sample['appleLayout']
                  ..['scopeSource'] = Remote.appleMusic
                  ..['scopeEpoch'] = 'live-${Remote.appleMusic}';
            if (!detail) rows['appleSection'] = section;
            if (section == 'Songs') rows['appleSongSearch'] = true;
            final items = rows['items'] as List;
            for (final row in items) {
              final index = int.parse((row['title'] as String).split(' ').last);
              if (i == 0 && run.startsWith('numbered start')) {
                row['position'] = index + (run.endsWith('moved') ? 9 : 0);
              }
              row['rowKey'] = index.toRadixString(16).padLeft(32, '0');
              if (run == 'changed' && index == 6) {
                row['subtitle'] = 'New credit';
              }
              if (run == 'original' && index == 11) {
                row.addAll({'thumbKey': hash, 'thumb': encoded});
              }
              if (run == 'new art' && index == 11) {
                row.addAll({
                  'thumbKey': digest(variant(3)),
                  'thumb': base64Encode(variant(3)),
                });
              }
            }
            if (run == 'wrong edge' && i == 1) rows.remove('previousId');
            if (run == 'partial' && i == 0) items[1]['position'] = 1;
            if (i == 0) {
              remote.accept(apple(frame: rows));
              if (!detail) await remote.enterTab(1);
            } else {
              remote.userScrolled(1);
              final pending = remote.extendLibrary();
              await Future<void>.delayed(Duration.zero);
              remote.accept(apple(frame: rows));
              await pending;
            }
            expect(remote.libraryInvalidated, isFalse, reason: '$run-$i');
          }
          expect(remote.libraryRows, hasLength(13));
          expect(
            disk.calls.map((e) => e.$1),
            List.filled(detail ? 3 : 2, 'browse'),
          );
          await remote.covers.settled;
          return remote;
        }

        for (final run in [
          'original',
          'same',
          'wrong edge',
          'changed',
          'partial',
          'moved',
          'gap',
          'new art',
          'after replacement',
          'numbered start',
          'numbered start moved',
          'after conflict',
        ]) {
          final r = await open(run);
          final current = r.libraryRows[11];
          final replacement = {
            'new art',
            'after replacement',
            'numbered start',
          }.contains(run);
          expect(
            r.thumbnail(current),
            replacement
                ? variant(3)
                : {'original', 'same'}.contains(run)
                ? jpg
                : null,
            reason: run,
          );
          expect(current['position'], isNull);
          expect(r.thumbnail(r.libraryRows[10]), isNull);
          if (current['thumbKey'] == null) {
            expect(r.thumbnail({...current, 'id': 'old'}), isNull);
          }
          // Only the single numbered row on a mixed page can be eligible
          // for the explicit playlist picture lookup.
          final numbered =
              run == 'partial' && (section.isEmpty || section == 'Playlists');
          if (!run.startsWith('numbered start')) {
            expect(r.missingLibraryCovers, numbered ? 1 : 0, reason: run);
          }
        }
      },
    );
  }
  // A downloaded Songs list can keep scrolling after its search field has
  // left the accessibility tree. The search action is separate from art.
  for (final invalid in [
    'search parent',
    'unverified clear',
    'orphan',
    'reverse',
    'other player',
    'expired epoch',
    'unsupported layout',
    'empty query',
    'non-text query',
    'partial numbers',
    'duplicate',
    'reordered',
  ]) {
    test('unsearchable Songs cannot inherit pictures for $invalid', () async {
      Future<Remote> open(bool seed) async {
        final r = await boot();
        final data =
            assisted(
              seed ? 'saved' : 'new',
              !seed && invalid == 'orphan' ? 1 : 0,
              [0, 1, 2, 3],
              positions: false,
              end: true,
            )..addAll({
              'appleSection': 'Songs',
              'appleLayout': 'tracks',
              'scopeSource': Remote.appleMusic,
              'scopeEpoch': 'live-${Remote.appleMusic}',
            });
        final items = data['items'] as List;
        for (final (i, row) in items.indexed) {
          row['rowKey'] = i.toRadixString(16).padLeft(32, '0');
          if (seed) {
            final image = variant(i);
            row.addAll({
              'thumbKey': digest(image),
              'thumb': base64Encode(image),
            });
          }
        }
        if (!seed) {
          switch (invalid) {
            case 'search parent':
              data['requestedParent'] = 'apple:search:Track';
            case 'unverified clear':
              data['requestedParent'] = 'ui:search-songs';
            case 'reverse':
              data['previousId'] = 'ui:new:previous';
            case 'expired epoch':
              data['scopeEpoch'] = 'old';
            case 'unsupported layout':
              data['appleLayout'] = 'albums';
            case 'empty query':
              data['appleSongQuery'] = '';
            case 'non-text query':
              data['appleSongQuery'] = false;
            case 'partial numbers':
              items[1]['position'] = 1;
            case 'duplicate':
              items[1]['rowKey'] = items[0]['rowKey'];
            case 'reordered':
              items.insert(0, items.removeAt(1));
          }
        }
        r.accept(
          apple(
            frame: data,
            scope: !seed && invalid == 'other player' ? other : player,
          ),
        );
        await r.covers.settled;
        return r;
      }

      final original = await open(true);
      expect(original.thumbnail(original.libraryRows.first), variant(0));
      final restored = await open(false);
      expect(restored.libraryRows, hasLength(4));
      for (final row in restored.libraryRows) {
        expect(restored.thumbnail(row), isNull);
      }
      expect(restored.hasSongSearch, isFalse);
      expect(restored.missingLibraryCovers, 0);
      expect(disk.calls, isEmpty);
    });
  }
  for (final gap in [
    'first',
    'later',
    'both',
    'return',
    'numbered',
    'after clearing search',
  ]) {
    test('restore Songs without a search control ($gap)', () async {
      Future<Remote> open(String run) async {
        final r = await boot();
        disk.calls.clear();
        for (var page = 0; page < 3; page++) {
          final search = switch (gap) {
            'first' => page != 0,
            'later' => page == 0,
            'after clearing search' => page == 0,
            'return' => run != 'original',
            _ => false,
          };
          final data =
              assisted(
                'songs-$run-$page',
                page,
                [for (var i = 0; i < 5; i++) page * 4 + i],
                from: page == 0 ? null : 'ui:songs-$run-${page - 1}:scroll',
                collection: 'live-$run',
                positions: gap == 'numbered' && run == 'original',
                end: page == 2,
              )..addAll({
                'appleSection': 'Songs',
                'appleLayout': 'tracks',
                'scopeSource': Remote.appleMusic,
                'scopeEpoch': 'live-${Remote.appleMusic}',
                if (gap == 'after clearing search' && page == 0)
                  'requestedParent': 'ui:search-songs',
                if (search) 'appleSongSearch': true,
                if (run == 'query') 'appleSongQuery': 'Track',
              });
          for (final (i, row) in (data['items'] as List).indexed) {
            final n = 4 * page + i;
            row['rowKey'] = n.toRadixString(16).padLeft(32, '0');
            if (run == 'changed' && n == 5) row['subtitle'] = 'New credit';
            if (run == 'original' && (page == 0 || i > 0)) {
              final image = variant(n);
              row.addAll({
                'thumbKey': digest(image),
                'thumb': base64Encode(image),
              });
            }
          }
          if (page == 0) {
            r.accept(apple(frame: data));
            await r.enterTab(1);
          } else {
            r.userScrolled(1);
            final pending = r.extendLibrary();
            await Future<void>.delayed(Duration.zero);
            r.accept(apple(frame: data));
            await pending;
          }
          if (!search) {
            expect(r.hasSongSearch, isFalse);
            expect(r.canSearchSongs, isFalse);
          }
        }
        expect(r.libraryRows, hasLength(13));
        await r.covers.settled;
        expect(disk.calls.map((e) => e.$1), ['browse', 'browse']);
        return r;
      }

      await open('original');
      for (final run in ['restart', 'changed', 'query']) {
        final r = await open(run);
        for (final (i, row) in r.libraryRows.indexed) {
          expect(row['position'], isNull);
          expect(
            r.thumbnail(row),
            run == 'query' || run == 'changed' && i >= 5 ? isNull : variant(i),
            reason: '$run / $i',
          );
        }
      }
    });
  }

  for (final detail in [false, true]) {
    for (final positions in ['absent', 'disappear', 'return', 'alternate']) {
      final pages = positions == 'disappear' ? 160 : 40;
      final count = 4 * pages + 1;
      test(
        'reopens $count ${detail ? "playlist" : "Songs"} images when positions $positions',
        () async {
          bool numbered(String run, int page) => switch (positions) {
            'disappear' => run == 'original',
            'return' => run != 'original',
            'alternate' => (run == 'original') == page.isEven,
            _ => false,
          };
          Future<Remote> scan(String run) async {
            final remote = await boot();
            disk.calls.clear();
            String? parent;
            if (detail) {
              final list = frame(revision: 'list-$run', count: 3)
                ..['scopeSource'] = Remote.appleMusic
                ..['scopeEpoch'] = 'live-${Remote.appleMusic}';
              if (positions == 'absent') {
                for (final row in list['items']) {
                  row.remove('position');
                }
              }
              remote.accept(apple(frame: list));
              await remote.enterTab(1);
              await remote.activateRow(
                remote.listIdentity!,
                0,
                remote.libraryRows.first,
              );
              parent = disk.calls.single.$2['parent'] as String;
            }
            final section = detail ? '' : 'Songs';
            final template = frame(section: section, count: 5, end: false);
            for (var page = 0; page < pages; page++) {
              final input =
                  assisted(
                    '$run-$page',
                    page,
                    List.generate(5, (i) => 4 * page + i),
                    from: page == 0 ? parent : 'ui:$run-${page - 1}:scroll',
                    collection: 'long-$run',
                    positions: numbered(run, page),
                    end: page == pages - 1,
                  )..addAll({
                    'title': template['title'],
                    'appleLayout': template['appleLayout'],
                    'scopeSource': Remote.appleMusic,
                    'scopeEpoch': 'live-${Remote.appleMusic}',
                    if (!detail) 'appleSection': section,
                    if (!detail) 'appleSongSearch': true,
                  });
              for (final (i, row) in (input['items'] as List).indexed) {
                final index = page * 4 + i;
                row['rowKey'] = index.toRadixString(16).padLeft(32, '0');
                if (run == 'original' && (page == 0 || i > 0)) {
                  final image = variant(index);
                  row.addAll({
                    'thumbKey': digest(image),
                    'thumb': base64Encode(image),
                  });
                }
                if (run == 'edited' && index == 101) {
                  row['subtitle'] = 'Different artist';
                }
              }
              if (page == 0) {
                remote.accept(apple(frame: input));
                if (!detail) await remote.enterTab(1);
              } else {
                remote.userScrolled(1);
                final pending = remote.extendLibrary();
                await Future<void>.delayed(Duration.zero);
                remote.accept(apple(frame: input));
                await pending;
              }
              expect(remote.libraryInvalidated, isFalse, reason: '$run-$page');
            }
            await remote.covers.settled;
            expect(remote.libraryRows, hasLength(count));
            expect(
              disk.calls.map((e) => e.$1),
              List.filled(detail ? pages : pages - 1, 'browse'),
            );
            return remote;
          }

          for (final run in [
            'original',
            'restart',
            if (positions == 'absent' || positions == 'disappear') 'edited',
          ]) {
            final remote = await scan(run);
            expect(remote.covers.savedCount, count);
            for (final (i, row) in remote.libraryRows.indexed) {
              expect(
                remote.thumbnail(row),
                run == 'edited' && i >= 101 ? isNull : variant(i),
                reason: '$run-$i',
              );
              expect(
                row['position'],
                numbered(run, i == 0 ? 0 : (i - 1) ~/ 4) ? i : null,
              );
            }
            expect(remote.missingLibraryCovers, 0);
          }
        },
      );
    }
  }

  test(
    'personal playlist header and song survive positions returning together',
    () async {
      final image = (await preparePersonalCover(jpg))!;
      Future<Remote> open(
        String visit, {
        bool numbered = true,
        bool change = false,
        int shift = 0,
      }) async {
        final remote = await boot();
        final parent = frame(revision: 'parent-$visit', count: 3)
          ..['scopeSource'] = Remote.appleMusic
          ..['scopeEpoch'] = 'live-${Remote.appleMusic}';
        if (!numbered) {
          for (final row in parent['items']) {
            row.remove('position');
          }
        }
        remote.accept(apple(frame: parent));
        await remote.enterTab(1);
        if (!numbered) {
          final target = remote.personalTarget(remote.libraryRows.first)!;
          expect(await remote.setPersonalCover(target, image), isTrue);
        }
        disk.calls.clear();
        await remote.activateRow(
          remote.listIdentity!,
          0,
          remote.libraryRows.first,
        );
        final detail = frame(revision: visit, count: 5, section: '')
          ..['collectionId'] = 'detail-$visit'
          ..['scopeSource'] = Remote.appleMusic
          ..['scopeEpoch'] = 'live-${Remote.appleMusic}'
          ..['requestedParent'] = disk.calls.single.$2['parent'];
        for (final row in detail['items']) {
          if (!numbered) {
            row.remove('position');
          } else {
            row['position'] += shift;
          }
        }
        if (change) detail['items'][1]['title'] = 'New neighbor';
        remote.accept(apple(frame: detail));
        await remote.covers.settled;
        expect(disk.calls.map((call) => call.$1), ['browse']);
        expect(remote.collectionCover, image);
        return remote;
      }

      final first = await open('without', numbered: false);
      final target = first.personalTarget(first.libraryRows[2])!;
      expect(await first.setPersonalCover(target, image), isTrue);
      await first.covers.settled;
      final changed = await open('different', change: true);
      expect(changed.thumbnail(changed.libraryRows[2]), isNull);
      final same = await open('same');
      expect(same.thumbnail(same.libraryRows[2]), image);
      expect(same.personalTarget(same.libraryRows[2])!.current, image);
      expect(same.thumbnail(same.libraryRows[3]), isNull);
      final moved = await open('moved', shift: 7);
      expect(moved.thumbnail(moved.libraryRows[2]), isNull);
      final again = await open('again');
      expect(again.thumbnail(again.libraryRows[2]), isNull);
      expect(again.covers.personalCount, 2);
    },
  );

  test(
    'playlist tracks without numbers restore only under the same parent',
    () async {
      final header = variant(711);
      final updated = variant(712);
      Future<Remote> open(String session, String variant) async {
        final remote = await boot();
        final parent = frame(revision: 'folders-$session', count: 3)
          ..['scopeSource'] = Remote.appleMusic
          ..['scopeEpoch'] = 'live-${Remote.appleMusic}';
        if (variant == 'new playlist') parent['items'][0]['rowKey'] = 'e' * 32;
        if (variant == 'replacement') {
          parent['items'][0].addAll({
            'thumbKey': digest(updated),
            'thumb': base64Encode(updated),
          });
        }
        if (variant == 'moved parent') {
          for (final row in parent['items']) {
            row['position'] += 7;
          }
        }
        if (variant == 'unverified') parent['items'][0].remove('position');
        if (variant.startsWith('unindexed')) {
          for (final row in parent['items']) {
            row.remove('position');
          }
          if (variant == 'unindexed changed') {
            parent['items'][2]['title'] = 'Another playlist';
          }
        }
        remote.accept(apple(frame: parent));
        await remote.enterTab(1);
        disk.calls.clear();
        await remote.activateRow(
          remote.listIdentity!,
          0,
          remote.libraryRows.first,
        );
        final id = disk.calls.single.$2['parent'];
        final detail = frame(revision: session, count: 5, section: '')
          ..['collectionId'] = 'collection-$session'
          ..['scopeSource'] = Remote.appleMusic
          ..['scopeEpoch'] = 'live-${Remote.appleMusic}'
          ..['requestedParent'] = id;
        final items = detail['items'] as List;
        if (variant == 'unindexed image') {
          detail.addAll({
            'thumbKey': digest(header),
            'thumb': base64Encode(header),
          });
        }
        if (variant == 'numbered' ||
            variant == 'conflict' ||
            variant == 'fresh numbers') {
          if (variant != 'fresh numbers') {
            items[2].addAll({'thumbKey': hash, 'thumb': encoded});
          }
          if (variant == 'conflict') {
            for (final row in items) {
              row['position'] += 2;
            }
          }
        } else {
          for (final row in items) {
            row.remove('position');
          }
        }
        if (variant == 'unpositioned image' || variant == 'unindexed image') {
          items[2].addAll({'thumbKey': hash, 'thumb': encoded});
        }
        if (variant == 'moved') items.add(items.removeAt(0));
        if (variant == 'partial') items[4]['position'] = 4;
        if (variant == 'different credit') {
          items[4]['subtitle'] = 'Other artist';
        }
        if (variant == 'album') detail['albumTracks'] = true;
        if (variant == 'clipped') items.removeLast();
        if (variant == 'different scope') detail['scopeEpoch'] = 'other';
        if (variant == 'previous') detail['previousId'] = 'ui:previous';
        remote.accept(apple(frame: detail));
        await remote.covers.settled;
        expect(disk.calls.map((call) => call.$1), ['browse']);
        return remote;
      }

      final unindexed = await open('unindexed-start', 'unindexed image');
      final returned = await open('unindexed-next', 'unindexed');
      expect(returned.collectionCover, header);
      expect(returned.thumbnail(returned.libraryRows[2]), jpg);
      expect(returned.missingLibraryCovers, 0);
      final changed = await open('unindexed-moved', 'unindexed changed');
      expect(changed.collectionCover, isNull);
      expect(changed.thumbnail(changed.libraryRows[2]), isNull);
      final recovered = await open('parent-has-positions', 'same');
      expect(recovered.collectionCover, header);
      expect(recovered.thumbnail(recovered.libraryRows[2]), jpg);
      final renumbered = await open('all-have-positions', 'fresh numbers');
      expect(renumbered.collectionCover, header);
      expect(renumbered.thumbnail(renumbered.libraryRows[2]), jpg);
      final replacement = await open('replacement', 'replacement');
      expect(replacement.collectionCover, updated);
      expect(replacement.thumbnail(replacement.libraryRows[2]), isNull);
      final moved = await open('moved-playlist', 'moved parent');
      expect(moved.collectionCover, isNull);
      expect(moved.thumbnail(moved.libraryRows[2]), isNull);
      await unindexed.clearCovers();
      final without = await open('start', 'unpositioned image');
      final same = await open('again', 'same');
      expect(same.thumbnail(same.libraryRows[2]), jpg);
      final unrelated = await open('other', 'new playlist');
      expect(unrelated.thumbnail(unrelated.libraryRows[2]), isNull);
      await without.clearCovers();
      final first = await open('first', 'numbered');
      expect(first.thumbnail(first.libraryRows[2]), jpg);
      for (final variant in [
        'same',
        'new playlist',
        'unverified',
        'moved',
        'different credit',
        'album',
        'partial',
        'clipped',
        'different scope',
        'previous',
        'same again',
      ]) {
        final next = await open('new-$variant', variant);
        final row = next.libraryRows[2];
        expect(row['position'], isNull);
        expect(
          next.thumbnail(row),
          variant.startsWith('same') ? jpg : null,
          reason: variant,
        );
        expect(next.thumbnail({...row, 'id': 'old'}), isNull);
        expect(next.thumbnail({...row, 'rowKey': '3' * 32}), isNull);
        expect(next.thumbnail(next.libraryRows[1]), isNull);
      }
      await open('renumbered', 'conflict');
      final last = await open('last', 'same');
      expect(last.thumbnail(last.libraryRows[2]), isNull);
    },
  );
}
