part of 'cover_store.dart';

/// Display associations only. A record cannot supply its own JPEG, action,
/// title, path or provider ID. The cache must also have independently checked
/// the matching file in this player's scope. Keep the JPEG and row budgets
/// independent so that repeated artwork cannot displace a library.
class _CoverLinks {
  static const _limit = CoverStore.linkLimit;
  static const _record = 96; // Scoped slot hash, JPEG hash and integrity hash.
  static const _fileLimit = _limit * _record * 3 ~/ 2;
  final _entries = <String, String>{};
  final _pending = <String, String>{};
  int _generation = 0;
  bool _compact = false;
  int _length = 0;
  bool get dirty => _pending.isNotEmpty;
  bool get full => _entries.length >= _limit;

  static File file(Directory dir) =>
      File.fromUri(dir.uri.resolve('cover-links-v1.dat'));

  static String _id(String player, String slot) =>
      sha256.convert(utf8.encode('link:1:$player:$slot')).toString();

  String? lookup(String player, String slot) =>
      _entries.isEmpty ? null : _entries[_id(player, slot)];

  void note(String player, String slot, String key) {
    final id = _id(player, slot);
    if (_entries[id] == key) return;
    _entries.remove(id);
    _entries[id] = key;
    _pending[id] = key;
    _trim();
  }

  void _trim() {
    while (_entries.length > _limit) {
      final oldest = _entries.keys.first;
      _entries.remove(oldest);
      _pending.remove(oldest);
    }
  }

  static Uint8List _encode(Map<String, String> entries) {
    final data = Uint8List(_record * entries.length);
    var offset = 0;
    for (final entry in entries.entries) {
      final identity = entry.key + entry.value;
      final start = offset;
      for (var n = 0; n < identity.length; n += 2) {
        data[offset++] = int.parse(identity.substring(n, n + 2), radix: 16);
      }
      final digest = sha256.convert(Uint8List.sublistView(data, start, offset));
      data.setAll(offset, digest.bytes);
      offset += 32;
    }
    return data;
  }

  static Map<String, String> _decode(Uint8List data) {
    final entries = <String, String>{};
    for (var offset = 0; offset + _record <= data.length; offset += _record) {
      final id = Uint8List.sublistView(data, offset, offset + 64);
      final digest = sha256.convert(id);
      final expected = Digest(
        Uint8List.sublistView(data, offset + 64, offset + _record),
      );
      if (digest != expected) throw const FormatException();
      final key = Digest(Uint8List.sublistView(id, 0, 32)).toString();
      final value = Digest(Uint8List.sublistView(id, 32)).toString();
      entries.remove(key);
      entries[key] = value;
      if (entries.length > _limit) entries.remove(entries.keys.first);
    }
    return entries;
  }

  // Avoid moving a large map into an isolate on each five-song page.
  // Only a cold read or an occasional compaction processes the full index.
  static Future<Map<String, String>> _read(Uint8List data) =>
      Isolate.run(() => _decode(data));
  static Future<Uint8List> _write(Map<String, String> rows) =>
      Isolate.run(() => _encode(rows));

  Future<void> load(Directory dir) async {
    final generation = _generation;
    final target = file(dir);
    try {
      if (await FileSystemEntity.type(target.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await target.length() > _fileLimit) {
        return;
      }
      final bytes = await target.readAsBytes();
      if (bytes.length > _fileLimit || generation != _generation) return;
      final disk = await _read(bytes);
      if (generation != _generation) return;
      _length = bytes.length;
      _compact = _length % _record != 0;
      // A row observed during startup always wins, even after an update.
      for (final id in _entries.keys) {
        disk.remove(id);
      }
      disk.addAll(_entries);
      _entries
        ..clear()
        ..addAll(disk);
      _trim();
    } catch (_) {
      // A damaged index cannot prevent ordinary cover or lyric reads.
      if (generation == _generation) _compact = true;
    }
  }

  Future<void> save(Directory dir) async {
    final generation = _generation;
    final target = file(dir);
    try {
      while (generation == _generation && dirty) {
        final type = await FileSystemEntity.type(
          target.path,
          followLinks: false,
        );
        if (type != FileSystemEntityType.file &&
            type != FileSystemEntityType.notFound) {
          return;
        }
        // New associations can arrive while reading the length. Make the
        // budget check and the snapshot together, after the final await.
        final length = type == FileSystemEntityType.file
            ? await target.length()
            : null;
        if (generation != _generation) return;
        final rewrite =
            _compact ||
            length != _length ||
            _length + _pending.length * _record > _fileLimit;
        final snapshot = Map.of(rewrite ? _entries : _pending);
        final data = snapshot.length > 64
            ? await _write(snapshot)
            : _encode(snapshot);
        if (generation != _generation) return;
        if (rewrite) {
          await _replaceCoverIndex(target, data);
        } else {
          await target.writeAsBytes(data, mode: FileMode.append);
        }
        if (generation != _generation) return;
        _length = (rewrite ? 0 : _length) + data.length;
        _compact = false;
        for (final entry in snapshot.entries) {
          if (_pending[entry.key] == entry.value) _pending.remove(entry.key);
        }
      }
    } catch (_) {
      if (generation == _generation) _compact = true;
    }
  }

  void clear() {
    _generation++;
    _length = 0;
    _entries.clear();
    _pending.clear();
    _compact = false;
  }
}
