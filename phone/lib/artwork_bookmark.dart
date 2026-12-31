part of 'cover_store.dart';

enum ArtworkStage { playlists, headers, songs, tracks, albums, artists }

/// A receipt for completed work. Never persist a title, search term, live
/// control, revision, or permission to start another read.
class ArtworkBookmark {
  const ArtworkBookmark({
    this.stage = ArtworkStage.playlists,
    this.checked = 0,
    this.missing = 0,
    this.skipped = 0,
    this.deferred = const [],
    this.finished = false,
    this.index = 0,
    this.order = '',
    this.songsDigest = '',
    this.pendingRows = 0,
    this.pendingMissing = 0,
  });

  final ArtworkStage stage;
  final int checked, missing, skipped;
  // One-based numbers in this exact scan order. Never a listing handle
  // or a request to start (or resume) a scan.
  final List<int> deferred;
  final bool finished;
  // The next playlist is a hint only. Re-read and match the complete order
  // before using the index, then locate the folder with fresh controls.
  final int index;
  final String order;
  final String songsDigest;
  // Display only. After a cold start re-verify the incomplete list from page
  // zero, replacing this estimate instead of adding its rows a second time.
  final int pendingRows, pendingMissing;
  int get total => checked + pendingRows;
  int get gaps => missing + pendingMissing;

  List<Object> get _record => [
    stage.index,
    checked,
    missing,
    skipped,
    index,
    order,
    pendingRows,
    pendingMissing,
    if (songsDigest.isNotEmpty) songsDigest,
    if (deferred.isNotEmpty) [finished, _numbers(deferred)],
  ];

  // At most 1,250 bytes for a 10,000-row playlist overview. Keep the
  // original eight- and nine-field records when no list was deferred.
  static String _numbers(List<int> numbers) {
    final bits = Uint8List((numbers.last + 7) ~/ 8);
    for (final n in numbers) {
      bits[(n - 1) ~/ 8] |= 1 << ((n - 1) % 8);
    }
    return base64Encode(bits);
  }

  static ArtworkBookmark? _parse(dynamic row) {
    if (row case [
      int step,
      int done,
      int gaps,
      int skipped,
      int index,
      String order,
      int pending,
      int left,
      ...final extra,
    ]) {
      var completed = false;
      var digest = '';
      final deferred = <int>[];
      if (extra.isNotEmpty && extra.first is String) {
        digest = extra.removeAt(0) as String;
        if (step != ArtworkStage.tracks.index ||
            order.isEmpty ||
            !CoverStore._hash.hasMatch(digest)) {
          return null;
        }
      }
      if (extra.isNotEmpty) {
        if (extra case [[bool finished, String encoded]]) {
          if (step < ArtworkStage.tracks.index ||
              order.isEmpty ||
              encoded.length > 1668 ||
              finished &&
                  (step != ArtworkStage.artists.index ||
                      index != 0 ||
                      pending != 0)) {
            return null;
          }
          try {
            final bits = base64Decode(encoded);
            if (bits.isEmpty || bits.length > 1250 || bits.last == 0) {
              return null;
            }
            for (var i = 0; i < bits.length * 8; i++) {
              if (bits[i ~/ 8] & (1 << (i % 8)) != 0) deferred.add(i + 1);
            }
          } on FormatException {
            return null;
          }
          if (deferred.length > skipped ||
              step == ArtworkStage.tracks.index && deferred.last > index) {
            return null;
          }
          completed = finished;
        } else {
          return null;
        }
      }
      if (step < 0 ||
          step >= ArtworkStage.values.length ||
          done < 0 ||
          done > 100050000 ||
          gaps < 0 ||
          gaps > done ||
          skipped < 0 ||
          skipped > 10000 ||
          index < 0 ||
          index > 10000 ||
          pending < 0 ||
          pending > 10000 ||
          left < 0 ||
          left > pending ||
          (order.isNotEmpty && !CoverStore._hash.hasMatch(order)) ||
          (index > 0 && order.isEmpty)) {
        return null;
      }
      return ArtworkBookmark(
        stage: ArtworkStage.values[step],
        checked: done,
        missing: gaps,
        skipped: skipped,
        index: index,
        order: order,
        songsDigest: digest,
        deferred: List.unmodifiable(deferred),
        finished: completed,
        pendingRows: pending,
        pendingMissing: left,
      );
    }
    return null;
  }
}

// Temporary evidence from one completed Downloaded Songs inventory.
// The source slot must still identify that exact verified JPEG. No labels,
// row numbers, commands or authority to start another read are stored.
typedef ArtworkSongProof = ({
  String identity,
  String jpeg,
  String slot,
  bool songsLayout,
});

class _ArtworkSongsFile {
  // Keep one optional inventory across all players. Only a receipt with
  // the matching digest can use it. Other players keep their progress.
  static const _limit = 10000;
  static const _bytes = _limit * 280 + 80;
  static File file(Directory dir) =>
      File.fromUri(dir.uri.resolve('artwork-songs-v1.json'));

  static String binding(String player, String session, String order) => sha256
      .convert(utf8.encode(jsonEncode(['songs:1', player, session, order])))
      .toString();

  static Future<(Uint8List, String)> encode(
    String binding,
    Map<String, ArtworkSongProof> rows,
  ) => Isolate.run(() {
    final bytes = utf8.encode(
      jsonEncode([
        binding,
        for (final entry in rows.entries)
          [
            entry.key,
            entry.value.identity,
            entry.value.slot,
            entry.value.jpeg,
            entry.value.songsLayout,
          ],
      ]),
    );
    return (bytes, sha256.convert(bytes).toString());
  });

  static Future<Map<String, ArtworkSongProof>> decode(
    Uint8List bytes,
    String digest,
    String binding,
  ) => Isolate.run(() {
    final records = <String, ArtworkSongProof>{};
    if (bytes.isEmpty ||
        bytes.length > _bytes ||
        sha256.convert(bytes).toString() != digest) {
      return records;
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! List ||
        data.length < 2 ||
        data.length > _limit + 1 ||
        data.first != binding) {
      return records;
    }
    for (final entry in data.skip(1)) {
      if (entry case [
        String credit,
        String identity,
        String slot,
        String jpeg,
        bool layout,
      ]) {
        if (records.containsKey(credit) ||
            ![credit, identity, slot, jpeg].every(CoverStore._hash.hasMatch)) {
          throw const FormatException();
        }
        records[credit] = (
          identity: identity,
          slot: slot,
          jpeg: jpeg,
          songsLayout: layout,
        );
      } else {
        throw const FormatException();
      }
    }
    return records;
  });

  static Future<void> discard(Directory dir) async {
    final path = file(dir);
    for (final target in [path, File('${path.path}.tmp')]) {
      if (await FileSystemEntity.type(target.path, followLinks: false) ==
          FileSystemEntityType.file) {
        await target.delete();
      }
    }
  }
}

class _ArtworkBookmarks {
  // Original 4 KiB plus room for eight bounded lists of deferred ordinals.
  static const _maxBytes = 20 * 1024;
  static File file(Directory dir) =>
      File.fromUri(dir.uri.resolve('artwork-progress-v1.json'));
  static String _id(String scope) =>
      sha256.convert(utf8.encode('artwork:1:$scope')).toString();
  static String _digest(String key, List<Object> values) =>
      sha256.convert(utf8.encode(jsonEncode([key, ...values]))).toString();
  final _entries = <String, ArtworkBookmark>{};

  ArtworkBookmark? lookup(String scope) =>
      CoverStore._scope.hasMatch(scope) ? _entries[_id(scope)] : null;

  void set(String scope, ArtworkBookmark? mark) {
    final key = _id(scope);
    _entries.remove(key);
    if (mark != null) _entries[key] = mark;
    while (_entries.length > 8) {
      // A past report should never displace an unfinished scan.
      _entries.remove(
        _entries.keys.firstWhere(
          (id) => id != key && _entries[id]!.finished,
          orElse: () => _entries.keys.first,
        ),
      );
    }
  }

  Future<void> load(Directory dir, bool Function() current) async {
    try {
      final path = file(dir);
      if (await FileSystemEntity.type(path.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await path.length() > _maxBytes) {
        return;
      }
      final text = await path.readAsString();
      if (!current() || text.length > _maxBytes) return;
      final rows = jsonDecode(text);
      if (rows is! Map || rows.length > 8) return;
      for (final entry in rows.entries) {
        final key = entry.key;
        if (key is! String || !CoverStore._hash.hasMatch(key)) continue;
        if (entry.value case [final row, String checksum]) {
          final mark = ArtworkBookmark._parse(row);
          if (mark != null && _digest(key, mark._record) == checksum) {
            _entries.putIfAbsent(key, () => mark);
          }
        }
      }
    } on IOException {
      // A missing receipt never affects the pictures themselves.
    } on FormatException {
      // The next explicit sync can begin with fresh reads.
    }
  }

  Future<void> write(Directory dir) async {
    final target = file(dir);
    if (_entries.isEmpty) {
      if (await FileSystemEntity.type(target.path, followLinks: false) ==
          FileSystemEntityType.file) {
        await target.delete();
      }
      return;
    }
    final text = jsonEncode({
      for (final entry in _entries.entries)
        entry.key: [
          entry.value._record,
          _digest(entry.key, entry.value._record),
        ],
    });
    await _replaceCoverIndex(target, utf8.encode(text));
  }
}

extension ArtworkReceipts on CoverStore {
  ArtworkBookmark? artworkBookmark(String scope) {
    final mark = _bookmarks.lookup(scope);
    return mark?.finished == true ? null : mark;
  }

  ArtworkBookmark? lastArtworkResult(String scope) {
    final mark = _bookmarks.lookup(scope);
    return mark?.finished == true ? mark : null;
  }

  Future<String> saveSongProofs(
    String player,
    String session,
    String order,
    Map<String, ArtworkSongProof?> unique,
  ) {
    if (!CoverStore._scope.hasMatch(player) ||
        session.isEmpty ||
        !CoverStore._hash.hasMatch(order) ||
        unique.isEmpty ||
        unique.length > _ArtworkSongsFile._limit) {
      return Future.value('');
    }
    final rows = <String, ArtworkSongProof>{};
    for (final entry in unique.entries) {
      final proof = entry.value;
      if (proof == null ||
          ![
            entry.key,
            proof.identity,
            proof.jpeg,
            proof.slot,
          ].every(CoverStore._hash.hasMatch) ||
          _slotHash(player, proof.slot) != proof.jpeg ||
          lookup(player, proof.jpeg) == null) {
        continue;
      }
      rows[entry.key] = proof;
    }
    if (rows.isEmpty) return Future.value('');
    final generation = _generation;
    final ready = start();
    final binding = _ArtworkSongsFile.binding(player, session, order);
    final task = _writes.then((_) async {
      await ready;
      final dir = _disk;
      if (dir == null || generation != _generation) return '';
      try {
        final (data, digest) = await _ArtworkSongsFile.encode(binding, rows);
        if (generation != _generation ||
            data.length > _ArtworkSongsFile._bytes) {
          return '';
        }
        await _replaceCoverIndex(_ArtworkSongsFile.file(dir), data);
        return generation == _generation ? digest : '';
      } on IOException {
        // Saving progress and previews is independent of this optional hint.
        return '';
      }
    });
    _writes = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }

  Future<Map<String, ArtworkSongProof>> loadSongProofs(
    String player,
    String session,
    String order,
    String digest,
  ) async {
    bool matches() {
      final mark = artworkBookmark(player);
      return mark != null &&
          mark.stage == ArtworkStage.tracks &&
          mark.order == order &&
          mark.songsDigest == digest;
    }

    if (!CoverStore._scope.hasMatch(player) ||
        session.isEmpty ||
        !CoverStore._hash.hasMatch(order) ||
        !CoverStore._hash.hasMatch(digest) ||
        !matches()) {
      return const {};
    }
    final generation = _generation;
    await _writes;
    final dir = _disk;
    if (dir == null || generation != _generation || !matches()) return const {};
    try {
      final path = _ArtworkSongsFile.file(dir);
      if (await FileSystemEntity.type(path.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await path.length() > _ArtworkSongsFile._bytes) {
        return const {};
      }
      final rows = await _ArtworkSongsFile.decode(
        await path.readAsBytes(),
        digest,
        _ArtworkSongsFile.binding(player, session, order),
      );
      if (generation != _generation || !matches()) return const {};
      rows.removeWhere(
        (_, entry) =>
            _slotHash(player, entry.slot) != entry.jpeg ||
            lookup(player, entry.jpeg) == null,
      );
      return rows;
    } on IOException {
      return const {};
    } on FormatException {
      return const {};
    }
  }

  // Serialize with JPEG and row-link writes. Clear covers is a barrier for
  // this index too. A failure must not poison the normal cover write queue.
  Future<bool> markArtwork(String scope, ArtworkBookmark? mark) {
    if (!CoverStore._scope.hasMatch(scope)) return Future.value(false);
    if (mark != null && mark.deferred.isNotEmpty) {
      var last = 0;
      for (final n in mark.deferred) {
        if (n <= last || n > 10000) return Future.value(false);
        last = n;
      }
      // Snapshot the list now, before a queued disk write runs.
      final checked = ArtworkBookmark._parse(mark._record);
      if (checked == null) return Future.value(false);
      mark = checked;
    } else if (mark?.finished == true) {
      return Future.value(false);
    }
    final generation = _generation;
    final ready = start();
    final previous = _bookmarks.lookup(scope);
    final discard =
        mark == null ||
        (previous?.songsDigest.isNotEmpty == true && mark.songsDigest.isEmpty);
    _bookmarks.set(scope, mark);
    final write = _writes.then((_) async {
      await ready;
      if (generation != _generation || _disk == null) return false;
      try {
        await _bookmarks.write(_disk!);
        if (discard &&
            generation == _generation &&
            !_bookmarks._entries.values.any((e) => e.songsDigest.isNotEmpty)) {
          try {
            await _ArtworkSongsFile.discard(_disk!);
          } on IOException {
            // The discarded file cannot be used without its receipt.
          }
        }
        return generation == _generation;
      } on IOException {
        return false;
      }
    });
    _writes = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }
}
