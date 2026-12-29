part of 'lyric_store.dart';

/// Displayed only after an exact miss. A version must be chosen explicitly
/// and revalidated against the search, active song and imported file.
class CollectionEdition {
  const CollectionEdition._(
    this._key,
    this._digest,
    this.title,
    this.artist,
    this.album,
    this.durationMs,
  );
  final String _key;
  final String _digest;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
}

typedef CollectionMatch = ({
  SavedLyrics? lyrics,
  List<CollectionEdition> versions,
  bool titleSearch,
  bool otherCredits,
  bool otherSpellings,
});

typedef _CollectedSong = ({
  String words,
  String group,
  String titleKey,
  String artist,
  String album,
  int durationMs,
});

/// One explicit, replaceable collection per approved player and source.
/// The phone derives every key. No path, player ID, key or command is
/// accepted from the selected file. Keep individual choices independent.
class LyricCollection {
  LyricCollection._(this.id, this._entries, this.skipped);
  static const maxBytes = 8 * 1024 * 1024;
  static const maxSongs = 4096;
  static const _format = 'dx340-lyrics-v1';
  static final _header = RegExp(
    r'^\[(ti|title|ar|artist|al|album)\s*:\s*([^\]]*)\]$',
    caseSensitive: false,
  );
  final String id;
  final Map<String, _CollectedSong> _entries;
  int get count => _entries.length;
  final int skipped;

  static String? identity(String player, String source) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(player) ||
        !{'com.ibasso.music', 'com.apple.android.music'}.contains(source)) {
      return null;
    }
    return sha256
        .convert(utf8.encode(jsonEncode([_format, player, source])))
        .toString();
  }

  static bool _matches(SongQuery song, String raw) {
    for (final row in const LineSplitter().convert(raw)) {
      final header = _header.firstMatch(row.trim());
      if (header == null) continue;
      final value = header[2]!.trim();
      final expected = switch (header[1]!.toLowerCase()) {
        'ti' || 'title' => song.title,
        'ar' || 'artist' => song.artist,
        _ => song.album,
      };
      if (value.isNotEmpty && value != expected) return false;
    }
    final document = LyricDocument.parse(raw);
    return document != null &&
        document.timed &&
        document.lines.last.atMs! <= song.durationMs &&
        document.lines.every(
          (line) => line.words.every((cue) => cue.ms <= song.durationMs),
        );
  }

  /// Bounded work off the rendering isolate, including strict UTF-8 validation.
  static Future<LyricCollection?> prepare(
    Uint8List bytes,
    String player,
    String source,
  ) async {
    final id = identity(player, source);
    if (id == null || bytes.isEmpty || bytes.length > maxBytes) return null;
    try {
      return await Isolate.run(() => _parse(bytes, player, source, id));
    } catch (_) {
      return null;
    }
  }

  static LyricCollection? _parse(
    Uint8List bytes,
    String player,
    String source,
    String id,
  ) {
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map || data['format'] != _format) return null;
    final songs = data['songs'];
    if (songs is! List || songs.isEmpty || songs.length > maxSongs) return null;
    final words = <String, _CollectedSong>{};
    final seen = <String>{};
    for (final item in songs) {
      if (item case {
        'title': final String title,
        'artist': final String artist,
        'album': final String album,
        'durationMs': final int duration,
      }) {
        final song = SongQuery(title, artist, album, duration);
        final key = song.storageKey(player, source);
        if (key == null || album.trim().isEmpty || duration < 1000) continue;
        // Even a malformed duplicate rules out automatic selection.
        if (!seen.add(key)) {
          words.remove(key);
          continue;
        }
        final raw = item['lrc'];
        final lrc = raw is String && raw.startsWith('\ufeff')
            ? raw.substring(1)
            : raw;
        if (lrc is! String ||
            lrc.length > LyricDocument.maxBytes ||
            !_matches(song, lrc)) {
          continue;
        }
        words[key] = (
          words: lrc,
          group: _group(id, song),
          titleKey: _titleKey(id, title),
          artist: artist,
          album: album,
          durationMs: duration,
        );
      }
    }
    return LyricCollection._(id, words, songs.length - words.length);
  }

  // One file keeps installation atomic. A bounded index at the front
  // allows a track change to read just the selected LRC, even on a miss.
  // Keep album names with the timed words for reviewing another recording.
  // New phone imports can include artist labels for a deliberate title
  // search. Older collections expose only exact artist-and-title lookup.
  // No separate song titles, player identifiers or file paths on disk.
  static String _titleKey(String id, String title) =>
      sha256.convert(utf8.encode(jsonEncode([id, title]))).toString();

  // Older indexes contain only exact title hashes. A few bounded queries
  // can find a different capitalization without storing or listing titles.
  // Never use a spelling as a recording key or discard edition qualifiers.
  static Map<String, String> _spellings(String id, String title) {
    final lower = title.toLowerCase();
    String capital(Match m) => m[0]!.toUpperCase();
    return {
      for (final variant in {
        lower,
        title.toUpperCase(),
        lower.replaceFirstMapped(RegExp(r'^.', unicode: true), capital),
        lower.replaceAllMapped(RegExp(r'(?:^|\s)\S', unicode: true), capital),
      })
        if (variant != title &&
            variant.toLowerCase() == lower &&
            SongQuery.valid(variant))
          _titleKey(id, variant): variant,
    };
  }

  static String _group(String id, SongQuery q) => sha256
      .convert(utf8.encode(jsonEncode([id, q.title, q.artist])))
      .toString();
  static const _indexLimit = 336 * maxSongs + 256;
  static const _privateLimit = 4 + _indexLimit + maxBytes;
  static String _digest(String key, String text) =>
      sha256.convert(utf8.encode(jsonEncode([key, text]))).toString();

  Uint8List _encode(bool includeArtists) {
    final payload = BytesBuilder(copy: false);
    final index = <String, List<Object>>{};
    for (final entry in _entries.entries) {
      final value = entry.value;
      final bytes = utf8.encode(value.words);
      final album = utf8.encode(value.album);
      // An update can preserve entries from a pre-title-search index.
      // Do not invent artist labels for these or discard their exact keys.
      final artist = includeArtists && value.artist.isNotEmpty
          ? utf8.encode(value.artist)
          : null;
      index[entry.key] = [
        payload.length,
        bytes.length,
        _digest(entry.key, value.words),
        value.group,
        album.length,
        value.durationMs,
        if (artist != null) ...[value.titleKey, artist.length],
      ];
      payload.add(album);
      payload.add(bytes);
      if (artist != null) payload.add(artist);
    }
    final header = utf8.encode(
      jsonEncode({
        'format': _format,
        'id': id,
        'index': index,
        if (includeArtists) 'artistLabels': true,
        'size': payload.length,
      }),
    );
    if (header.length > _indexLimit || payload.length > maxBytes) {
      throw const FormatException();
    }
    final length = ByteData(4)..setUint32(0, header.length);
    return (BytesBuilder(copy: false)
          ..add(length.buffer.asUint8List())
          ..add(header)
          ..add(payload.takeBytes()))
        .takeBytes();
  }

  // Apple Music can drop the fraction after reconnecting. Check all IDs
  // before reading text, irrespective of the 24-item manual preview limit.
  // Compare a whole second with a precise duration only. Never round two
  // different precise durations into the same recording.
  static String? _wholeSecond(
    Map index,
    String id,
    SongQuery song,
    String player,
    String source,
  ) {
    final start = song.durationMs ~/ 1000 * 1000;
    if (start < 1000) return null;
    final group = _group(id, song);
    String? match;
    for (final item in index.entries) {
      if (item.value case [
        _,
        _,
        _,
        final String other,
        _,
        final int duration,
        ...,
      ]) {
        if (group != other || duration < start || duration >= start + 1000) {
          continue;
        }
        final key = SongQuery(
          song.title,
          song.artist,
          song.album,
          duration,
        ).storageKey(player, source);
        if (key == null || key != item.key) continue;
        if (match != null || (song.durationMs != start && duration != start)) {
          return null;
        }
        match = key;
      }
    }
    return match;
  }

  static Future<
    ({
      int count,
      String? lyric,
      List<CollectionEdition> versions,
      bool titleSearch,
      bool otherCredits,
      bool otherSpellings,
    })?
  >
  _inspect(
    String path,
    String id,
    String? key, {
    String? expectedDigest,
    bool titleOnly = false,
    bool checkCaseVariants = false,
    SongQuery? alternativesFor,
    String? player,
    String? source,
  }) => Isolate.run(() async {
    final input = await File(path).open();
    try {
      final length = await input.length();
      if (length < 5 || length > _privateLimit) return null;
      final n = ByteData.sublistView(await input.read(4)).getUint32(0);
      if (n < 1 || n > _indexLimit || 4 + n >= length) return null;
      final data = jsonDecode(utf8.decode(await input.read(n)));
      final size = length - 4 - n;
      if (data is! Map ||
          data['id'] != id ||
          data['format'] != _format ||
          data['size'] != size ||
          size > maxBytes) {
        return null;
      }
      final index = data['index'];
      if (index is! Map || index.isEmpty || index.length > maxSongs) {
        return null;
      }
      final titleSearch = data['artistLabels'] == true;
      if (titleOnly && (!titleSearch || key != null)) return null;
      final versions = <CollectionEdition>[];
      var otherCredits = false;
      var otherSpellings = false;
      String? lyric;
      var lookup = key;
      if (lookup != null &&
          !index.containsKey(lookup) &&
          expectedDigest == null &&
          alternativesFor != null &&
          source != null &&
          source == 'com.apple.android.music' &&
          player != null) {
        lookup = _wholeSecond(index, id, alternativesFor, player, source);
      }
      if (lookup != null && index.containsKey(lookup)) {
        if (index[lookup] case [
          final int start,
          final int count,
          final String digest,
          final String _,
          final int albumLength,
          final int _,
          ...,
        ]) {
          if (start < 0 ||
              count < 1 ||
              count > LyricDocument.maxBytes ||
              albumLength < 1 ||
              albumLength > 2048 ||
              start > size - count - albumLength ||
              (expectedDigest != null && expectedDigest != digest)) {
            return null;
          }
          await input.setPosition(4 + n + start + albumLength);
          final bytes = await input.read(count);
          if (bytes.length != count) return null;
          final text = utf8.decode(bytes);
          if (_digest(lookup, text) != digest) return null;
          lyric = text;
        } else {
          return null;
        }
      } else if (alternativesFor != null && player != null && source != null) {
        final song = alternativesFor;
        final group = _group(id, song);
        final titleKey = titleSearch ? _titleKey(id, song.title) : null;
        final alternatives = titleSearch && (!titleOnly || checkCaseVariants)
            ? _spellings(id, song.title)
            : const <String, String>{};
        // On a miss the existing title hashes can tell us whether to
        // offer a search. Only a tap may read different artist labels.
        final choices =
            <
              ({
                int start,
                int count,
                String digest,
                String key,
                String title,
                int albumLength,
                int duration,
                int artistLength,
              })
            >[];
        for (final item in index.entries) {
          if (item.value case [
            final int start,
            final int count,
            final String digest,
            final String other,
            final int albumLength,
            final int duration,
            ...final tail,
          ]) {
            final named =
                titleKey != null && tail.length == 2 && tail.last is int;
            final sameTitle = named && tail.first == titleKey;
            final alternate = named ? alternatives[tail.first] : null;
            if (titleOnly
                ? !sameTitle && alternate == null
                : other != group && !sameTitle && alternate == null) {
              continue;
            }
            final checkArtist = titleOnly || other != group;
            final artistLength = checkArtist ? tail.last as int : 0;
            if (start < 0 ||
                count < 1 ||
                count > LyricDocument.maxBytes ||
                albumLength < 1 ||
                albumLength > 2048 ||
                artistLength < (checkArtist ? 1 : 0) ||
                artistLength > 2048 ||
                start > size - count - albumLength - artistLength ||
                duration < 1000 ||
                duration > 86400000 ||
                !LyricStore._key.hasMatch(digest) ||
                !LyricStore._key.hasMatch(other) ||
                !LyricStore._key.hasMatch(item.key)) {
              continue;
            }
            if (!titleOnly && other != group) {
              if (sameTitle) otherCredits = true;
              if (alternate != null) otherSpellings = true;
              continue;
            }
            choices.add((
              title: alternate ?? song.title,
              start: start,
              count: count,
              digest: digest,
              key: item.key as String,
              albumLength: albumLength,
              duration: duration,
              artistLength: artistLength,
            ));
          }
        }
        // Bound label reads even if a compilation repeats a title many times.
        // The nearest edit may occur beyond the first 24 entries in the file.
        choices.sort((a, b) {
          final delta = (a.duration - song.durationMs).abs().compareTo(
            (b.duration - song.durationMs).abs(),
          );
          return delta != 0 ? delta : a.start.compareTo(b.start);
        });
        for (final choice in choices.take(24)) {
          final pos = 4 + n + choice.start;
          await input.setPosition(pos);
          final label = await input.read(choice.albumLength);
          if (label.length != choice.albumLength) continue;
          final album = utf8.decode(label);
          var artist = song.artist;
          if (titleOnly) {
            await input.setPosition(pos + choice.albumLength + choice.count);
            final bytes = await input.read(choice.artistLength);
            if (bytes.length != choice.artistLength) continue;
            artist = utf8.decode(bytes);
          }
          final candidate = SongQuery(
            choice.title,
            artist,
            album,
            choice.duration,
          );
          if (album.trim().isEmpty ||
              candidate.storageKey(player, source) != choice.key) {
            continue;
          }
          versions.add(
            CollectionEdition._(
              choice.key,
              choice.digest,
              choice.title,
              artist,
              album,
              choice.duration,
            ),
          );
        }
      }
      return (
        count: index.length,
        lyric: lyric,
        versions: versions,
        titleSearch: titleSearch,
        otherCredits: otherCredits,
        otherSpellings: otherSpellings,
      );
    } finally {
      await input.close();
    }
  });
}

enum CollectionOrder { absent, playerFirst, phoneFirst }

extension Collections on LyricStore {
  File _collection(Directory dir, String id) =>
      _path(dir, 'collection-$id.dxlc');

  // This choice belongs to one import, not to the whole app. Older
  // collections keep working, with the Music folder checked first.
  File _priority(Directory dir, String id) =>
      _path(dir, 'prefer-$id.dxlc-order');

  // The reader needs to know whether a second copy is possible. Only
  // inspect file types and the preference here, never scan the whole import.
  Future<CollectionOrder> collectionOrder(String id) =>
      _run(CollectionOrder.absent, (dir) async {
        if (!LyricStore._key.hasMatch(id) ||
            await FileSystemEntity.type(
                  _collection(dir, id).path,
                  followLinks: false,
                ) !=
                FileSystemEntityType.file) {
          return CollectionOrder.absent;
        }
        final flag = _priority(dir, id);
        final first =
            await FileSystemEntity.type(flag.path, followLinks: false) ==
                FileSystemEntityType.file &&
            await flag.length() == id.length &&
            await flag.readAsString() == id;
        return first ? CollectionOrder.phoneFirst : CollectionOrder.playerFirst;
      });

  Future<bool> collectionFirst(String id) async =>
      await collectionOrder(id) == CollectionOrder.phoneFirst;

  Future<bool> _clearPriority(Directory dir, String id) async {
    final flag = _priority(dir, id);
    final type = await FileSystemEntity.type(flag.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return true;
    if (type != FileSystemEntityType.file) return false;
    await flag.delete();
    return true;
  }

  Future<bool> setCollectionFirst(
    String id,
    bool enabled, {
    bool Function()? active,
  }) => _run(false, (dir) async {
    if (!LyricStore._key.hasMatch(id)) return false;
    final file = _collection(dir, id);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        (enabled &&
            await LyricCollection._inspect(file.path, id, null) == null) ||
        active?.call() == false) {
      return false;
    }
    if (!enabled) return _clearPriority(dir, id);
    final flag = _priority(dir, id);
    final type = await FileSystemEntity.type(flag.path, followLinks: false);
    if (type == FileSystemEntityType.file) {
      if (await flag.length() == id.length &&
          ascii.decode(await flag.readAsBytes(), allowInvalid: true) == id) {
        return true;
      }
      if (active?.call() == false || !await _clearPriority(dir, id)) {
        return false;
      }
    } else if (type != FileSystemEntityType.notFound) {
      return false;
    }
    // A partial write is never a valid preference.
    if (active?.call() == false) return false;
    await flag.create(exclusive: true);
    await flag.writeAsString(id, flush: true);
    return true;
  });

  /// Zero means absent. An unreadable file is never treated as free space.
  Future<int> collectionCount(String id) => _run(-1, (dir) async {
    if (!LyricStore._key.hasMatch(id)) return -1;
    final file = _collection(dir, id);
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return 0;
    if (type != FileSystemEntityType.file) return -1;
    return (await LyricCollection._inspect(file.path, id, null))?.count ?? -1;
  });

  Future<CollectionMatch?> lookupCollection(
    SongQuery song,
    String player,
    String source, {
    CollectionEdition? version,
    bool listOnly = false,
    bool titleOnly = false,
    bool checkCaseVariants = false,
    bool exactOnly = false,
  }) {
    final id = LyricCollection.identity(player, source);
    final track = version == null
        ? song
        : SongQuery(song.title, song.artist, version.album, version.durationMs);
    final key = track.storageKey(player, source);
    if (id == null ||
        key == null ||
        (exactOnly &&
            (listOnly || version != null || song.album.trim().isEmpty)) ||
        (listOnly && version != null) ||
        (titleOnly && !listOnly) ||
        (checkCaseVariants && !titleOnly) ||
        song.storageKey(player, source) == null ||
        (version != null && version._key != key)) {
      return Future.value();
    }
    return _run<CollectionMatch?>(null, (dir) async {
      final file = _collection(dir, id);
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      final row = await LyricCollection._inspect(
        file.path,
        id,
        // A missing player album may offer previews, never an automatic match.
        listOnly || track.album.trim().isEmpty ? null : key,
        alternativesFor: version == null && !exactOnly ? song : null,
        player: player,
        source: source,
        expectedDigest: version?._digest,
        titleOnly: titleOnly,
        checkCaseVariants: checkCaseVariants,
      );
      if (row == null) return null;
      final raw = row.lyric;
      if (raw == null) {
        return (
          lyrics: null,
          titleSearch: row.titleSearch,
          otherCredits: row.otherCredits,
          otherSpellings: row.otherSpellings,
          versions: List<CollectionEdition>.unmodifiable(row.versions),
        );
      }
      final doc = LyricDocument.parse(raw);
      if (doc == null ||
          !doc.timed ||
          doc.lines.last.atMs! > track.durationMs) {
        return null;
      }
      return (
        lyrics: SavedLyrics(doc, 'import'),
        titleSearch: row.titleSearch,
        otherCredits: false,
        otherSpellings: false,
        versions: const <CollectionEdition>[],
      );
    });
  }

  Future<SavedLyrics?> fromCollection(
    SongQuery song,
    String player,
    String source,
  ) async => (await lookupCollection(song, player, source))?.lyrics;

  Future<bool> installCollection(
    LyricCollection batch, {
    bool includeArtists = false,
    bool Function()? active,
  }) => _run(false, (dir) async {
    if (batch.count == 0 ||
        !LyricStore._key.hasMatch(batch.id) ||
        active?.call() == false) {
      return false;
    }
    final file = _collection(dir, batch.id);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      return false;
    }
    final bytes = await _encodeCollection(batch, includeArtists);
    return _writeCollection(dir, batch.id, bytes, active: active);
  });

  Future<bool> _writeCollection(
    Directory dir,
    String id,
    Uint8List bytes, {
    bool Function()? active,
    String? expected,
  }) async {
    if (bytes.length > LyricCollection._privateLimit ||
        active?.call() == false) {
      return false;
    }
    final file = _collection(dir, id);
    final staging = await dir.createTemp('import-');
    final stage = _path(staging, 'collection.tmp');
    try {
      await stage.writeAsBytes(bytes, flush: true);
      if (expected != null) {
        if (!await _CollectionUpdate.unchanged(file.path, expected)) {
          return false;
        }
      } else if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.notFound ||
          !await _clearPriority(dir, id)) {
        return false;
      }
      // All imports run on the store's serial queue. Recheck the grant
      // after the last asynchronous operation and commit in one rename.
      if (active?.call() == false) return false;
      stage.renameSync(file.path);
      return true;
    } finally {
      try {
        if (await stage.exists()) await stage.delete();
        await staging.delete();
      } on FileSystemException {
        // A cleanup failure does not undo a completed atomic rename.
      }
    }
  }

  static Future<Uint8List> _encodeCollection(
    LyricCollection batch,
    bool includeArtists,
  ) => Isolate.run(() => batch._encode(includeArtists));

  Future<bool> removeCollection(String id) => _run(false, (dir) async {
    if (!LyricStore._key.hasMatch(id)) return false;
    final file = _collection(dir, id);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    if (!await _clearPriority(dir, id)) return false;
    await file.delete();
    return true;
  });
}
