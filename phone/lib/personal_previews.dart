part of 'cover_store.dart';

/// Phone-only, user-selected art. No original file, path, EXIF data, source
/// label or provider-supplied picture shares this namespace. Automatic cover
/// eviction never removes a personal choice.
class _PersonalPreviews {
  static const int limit = 128;
  static const _max = 48 * 1024;
  static final _filePattern = RegExp(
    r'^personal-v1-([0-9a-f]{64})\.dximg(\.tmp)?$',
  );
  final _rows = <String, Uint8List>{};
  final _forSongs = <String>{};
  bool forSongs(String id) => _forSongs.contains(id);
  int _generation = 0;
  int get length => _rows.length;
  Uint8List? lookup(String id) => _rows[id];

  static bool _valid(Uint8List bytes) {
    if (bytes.length < 45 || bytes.length > _max) return false;
    final data = ByteData.sublistView(bytes);
    return data.getUint32(0) == 0x89504e47 &&
        data.getUint32(4) == 0x0d0a1a0a &&
        data.getUint32(8) == 13 &&
        data.getUint32(12) == 0x49484452 &&
        data.getUint32(16) == 96 &&
        data.getUint32(20) == 96 &&
        data.getUint32(bytes.length - 8) == 0x49454e44;
  }

  // A separate digest domain records explicit consent to reuse a folder
  // picture. Old individual images always load with that choice off.
  static Digest _digest(String id, Uint8List png, {bool forSongs = false}) =>
      sha256.convert([
        if (forSongs) ...'music-children-v1:'.codeUnits,
        ...id.codeUnits,
        ...png,
      ]);

  Future<void> load(Directory dir) async {
    final generation = _generation;
    try {
      await for (final file in dir.list(followLinks: false)) {
        if (generation != _generation || _rows.length >= limit) return;
        if (file is! File) continue;
        final match = _filePattern.firstMatch(file.uri.pathSegments.last);
        if (match == null || match[2] != null) continue;
        try {
          if (await file.length() > _max + 32) continue;
          final bytes = await file.readAsBytes();
          if (generation != _generation) return;
          if (bytes.length < 32) continue;
          final png = Uint8List.sublistView(bytes, 32);
          final id = match[1]!;
          if (!_valid(png)) continue;
          final expected = Digest(Uint8List.sublistView(bytes, 0, 32));
          if (expected != _digest(id, png)) {
            if (expected != _digest(id, png, forSongs: true)) continue;
            _forSongs.add(id);
          }
          _rows[id] = png;
        } on FileSystemException {
          // Do not remove the user's choice on a transient read failure.
        }
      }
    } on FileSystemException {
      // A storage error must not prevent reconnecting to the player.
    }
  }

  Future<bool> update(
    Directory dir,
    String id,
    Uint8List? bytes,
    bool Function() active, {
    required bool forSongs,
  }) async {
    final generation = _generation;
    if (!CoverStore._hash.hasMatch(id) ||
        bytes != null &&
            (!_valid(bytes) ||
                _rows.length >= limit && !_rows.containsKey(id))) {
      return false;
    }
    final file = File.fromUri(dir.uri.resolve('personal-v1-$id.dximg'));
    final staging = File('${file.path}.tmp');
    try {
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        return false;
      }
      if (bytes == null) {
        if (!active() || !_rows.containsKey(id)) return false;
        if (type == FileSystemEntityType.file) await file.delete();
        if (generation != _generation) return false;
        _rows.remove(id);
        _forSongs.remove(id);
        return true;
      }
      final png = Uint8List.fromList(bytes);
      final partial = await FileSystemEntity.type(
        staging.path,
        followLinks: false,
      );
      if (partial == FileSystemEntityType.file) {
        await staging.delete();
      } else if (partial != FileSystemEntityType.notFound) {
        return false;
      }
      await staging.create(exclusive: true);
      try {
        await staging.writeAsBytes([
          ..._digest(id, png, forSongs: forSongs).bytes,
          ...png,
        ], flush: true);
        // Commit only after rechecking the visible item. Once renamed, a
        // navigation event cannot undo a completed write. A queued clear
        // still invalidates this generation and removes the file.
        if (!active()) return false;
        await staging.rename(file.path);
        if (generation != _generation) return false;
        _rows[id] = png;
        if (forSongs) {
          _forSongs.add(id);
        } else {
          _forSongs.remove(id);
        }
        return true;
      } finally {
        if (await staging.exists()) await staging.delete();
      }
    } on FileSystemException {
      return false;
    }
  }

  void reset() {
    _generation++;
    _rows.clear();
    _forSongs.clear();
  }

  Future<void> clearFiles(Directory dir) async {
    await for (final file in dir.list(followLinks: false)) {
      if (file is File && _filePattern.hasMatch(file.uri.pathSegments.last)) {
        await file.delete();
      }
    }
  }
}
