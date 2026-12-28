part of 'lyric_store.dart';

/// A review is tied to the exact bytes checked on this phone. No file or
/// priority change is made until the user chooses how to handle overlaps.
class CollectionReview {
  CollectionReview._(this._current, this._incoming, this._before) {
    var keepSize = 0;
    var updateSize = 0;
    for (final item in _current.entries) {
      final n = _size(item.value);
      keepSize += n;
      final proposed = _incoming._entries[item.key];
      if (proposed != null && proposed != item.value) {
        _changed++;
        updateSize += _size(proposed);
      } else {
        updateSize += n;
      }
    }
    for (final item in _incoming._entries.entries) {
      if (_current.containsKey(item.key)) continue;
      final n = _size(item.value);
      _added++;
      keepSize += n;
      updateSize += n;
    }
    _keepBytes = keepSize;
    _updateBytes = updateSize;
  }

  final Map<String, _CollectedSong> _current;
  final LyricCollection _incoming;
  final String _before;
  int _added = 0, _changed = 0;
  late final int _keepBytes, _updateBytes;

  static int _size(_CollectedSong song) =>
      utf8.encode(song.words).length +
      utf8.encode(song.album).length +
      utf8.encode(song.artist).length;

  String get id => _incoming.id;
  int get added => _added;
  int get changed => _changed;
  int get skipped => _incoming.skipped;
  int get total => _current.length + added;

  bool canApply({required bool replaceChanged}) =>
      total <= LyricCollection.maxSongs &&
      (added > 0 || (replaceChanged && changed > 0)) &&
      (replaceChanged ? _updateBytes : _keepBytes) <= LyricCollection.maxBytes;

  Uint8List _encode(bool replaceChanged) {
    final next = Map.of(_current);
    for (final item in _incoming._entries.entries) {
      if (replaceChanged || !next.containsKey(item.key)) {
        next[item.key] = item.value;
      }
    }
    return LyricCollection._(id, next, 0)._encode(true);
  }
}

/// Normal song changes still seek to just one entry. An explicit update is
/// the only operation that needs the complete previous collection.
abstract final class _CollectionUpdate {
  static Future<Uint8List?> _read(String path) async {
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    final input = await File(path).open();
    try {
      final length = await input.length();
      if (length < 5 || length > LyricCollection._privateLimit) return null;
      final bytes = await input.read(length);
      if (bytes.length != length || length != await input.length()) return null;
      return bytes;
    } finally {
      await input.close();
    }
  }

  static Future<bool> unchanged(String path, String expected) =>
      Isolate.run(() async {
        final bytes = await _read(path);
        return bytes != null && sha256.convert(bytes).toString() == expected;
      });

  static Future<CollectionReview?> review(
    String path,
    LyricCollection batch,
  ) => Isolate.run(() async {
    final bytes = await _read(path);
    if (bytes == null) return null;
    final n = ByteData.sublistView(bytes).getUint32(0);
    final body = n + 4;
    final size = bytes.length - body;
    if (n < 1 ||
        n > LyricCollection._indexLimit ||
        size < 1 ||
        size > LyricCollection.maxBytes) {
      return null;
    }
    final data = jsonDecode(utf8.decode(Uint8List.sublistView(bytes, 4, body)));
    if (data is! Map ||
        data['id'] != batch.id ||
        data['format'] != LyricCollection._format ||
        data['size'] != size ||
        (data.containsKey('artistLabels') && data['artistLabels'] != true)) {
      return null;
    }
    final index = data['index'];
    if (index is! Map<String, dynamic> ||
        index.isEmpty ||
        index.length > LyricCollection.maxSongs) {
      return null;
    }
    final old = <String, _CollectedSong>{};
    var cursor = 0;
    for (final item in index.entries) {
      if (item.value case [
        final int offset,
        final int count,
        final String digest,
        final String group,
        final int albumLength,
        final int duration,
        ...final tail,
      ]) {
        final key = item.key;
        if (offset != cursor ||
            count < 1 ||
            count > LyricDocument.maxBytes ||
            albumLength < 1 ||
            albumLength > 2048 ||
            duration < 1000 ||
            duration > 86400000 ||
            !LyricStore._key.hasMatch(key) ||
            !LyricStore._key.hasMatch(group)) {
          return null;
        }
        var titleKey = '';
        var artistLength = 0;
        if (tail.isNotEmpty) {
          if (tail case [final String title, final int length]) {
            if (data['artistLabels'] != true ||
                !LyricStore._key.hasMatch(title) ||
                length < 1 ||
                length > 2048) {
              return null;
            }
            titleKey = title;
            artistLength = length;
          } else {
            return null;
          }
        }
        cursor += albumLength + count + artistLength;
        if (cursor > size) return null;
        final start = body + offset;
        final end = start + albumLength + count;
        final album = utf8.decode(
          Uint8List.sublistView(bytes, start, start + albumLength),
        );
        final words = utf8.decode(
          Uint8List.sublistView(bytes, start + albumLength, end),
        );
        final artist = utf8.decode(
          Uint8List.sublistView(bytes, end, body + cursor),
        );
        if (!SongQuery.valid(album) ||
            album.trim().isEmpty ||
            !SongQuery.valid(artist) ||
            (artistLength > 0 && artist.trim().isEmpty) ||
            LyricCollection._digest(key, words) != digest) {
          return null;
        }
        old[key] = (
          words: words,
          group: group,
          titleKey: titleKey,
          artist: artist,
          album: album,
          durationMs: duration,
        );
      } else {
        return null;
      }
    }
    if (cursor != size) return null;
    return CollectionReview._(old, batch, sha256.convert(bytes).toString());
  });

  static Future<Uint8List> encode(CollectionReview plan, bool replace) =>
      Isolate.run(() => plan._encode(replace));
}

extension UpdateCollections on LyricStore {
  Future<CollectionReview?> reviewCollection(LyricCollection batch) =>
      _run<CollectionReview?>(null, (dir) async {
        if (batch.count == 0 || !LyricStore._key.hasMatch(batch.id)) {
          return null;
        }
        return _CollectionUpdate.review(_collection(dir, batch.id).path, batch);
      });

  Future<bool> updateCollection(
    CollectionReview plan, {
    required bool replaceChanged,
    required bool Function() active,
  }) => _run(false, (dir) async {
    if (!active() || !plan.canApply(replaceChanged: replaceChanged)) {
      return false;
    }
    final bytes = await _CollectionUpdate.encode(plan, replaceChanged);
    return _writeCollection(
      dir,
      plan.id,
      bytes,
      active: active,
      expected: plan._before,
    );
  });
}
