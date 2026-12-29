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
    this.index = 0,
    this.order = '',
    this.pendingRows = 0,
    this.pendingMissing = 0,
  });

  final ArtworkStage stage;
  final int checked, missing, skipped;
  // The next playlist is a hint only. Re-read and match the complete order
  // before using the index, then locate the folder with fresh controls.
  final int index;
  final String order;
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
  ];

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
    ]) {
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
        pendingRows: pending,
        pendingMissing: left,
      );
    }
    return null;
  }
}

class _ArtworkBookmarks {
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
      _entries.remove(_entries.keys.first);
    }
  }

  Future<void> load(Directory dir, bool Function() current) async {
    try {
      final path = file(dir);
      if (await FileSystemEntity.type(path.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await path.length() > 4096) {
        return;
      }
      final text = await path.readAsString();
      if (!current() || text.length > 4096) return;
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
    final tmp = File('${target.path}.tmp');
    for (final f in [target, tmp]) {
      final kind = await FileSystemEntity.type(f.path, followLinks: false);
      if (kind != FileSystemEntityType.file &&
          kind != FileSystemEntityType.notFound) {
        throw const FileSystemException('Progress storage unavailable');
      }
    }
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(target.path);
  }
}

extension ArtworkReceipts on CoverStore {
  ArtworkBookmark? artworkBookmark(String scope) => _bookmarks.lookup(scope);

  // Serialize with JPEG and row-link writes. Clear covers is a barrier for
  // this index too. A failure must not poison the normal cover write queue.
  Future<bool> markArtwork(String scope, ArtworkBookmark? mark) {
    if (!CoverStore._scope.hasMatch(scope)) return Future.value(false);
    final generation = _generation;
    final ready = start();
    _bookmarks.set(scope, mark);
    final write = _writes.then((_) async {
      await ready;
      if (generation != _generation || _disk == null) return false;
      try {
        await _bookmarks.write(_disk!);
        return generation == _generation;
      } on IOException {
        return false;
      }
    });
    _writes = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }
}
