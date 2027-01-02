import 'dart:convert';
import 'dart:io';
import 'package:characters/characters.dart';

/// Optional display names in private phone storage. No Bluetooth addresses,
/// credentials or account sync. The native client supplies the local keys.
class PlayerNames {
  PlayerNames(this._directory);

  static const limit = 32;
  static const _maxBytes = 64 * 1024;
  static final _scope = RegExp(r'^[0-9a-f]{32}$');
  static final _unsafe = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u061c\u200b\u200e\u200f\u2028-\u202e\u2060-\u206f\ufeff]',
  );

  final Future<String?> Function() _directory;
  Map<String, String>? _names;
  bool _working = false;
  bool get ready => _names != null;
  String? operator [](String scope) => _names?[scope];

  static bool validScope(String scope) =>
      scope.length == 32 && _scope.hasMatch(scope);

  static String display(String name, {String fallback = 'Player'}) {
    final visible = name.replaceAll(_unsafe, '').trim();
    return visible.isEmpty ? fallback : visible.characters.take(60).toString();
  }

  // Allow emoji sequences and accented characters. Bound combining sequences.
  static bool valid(String name) =>
      name.isNotEmpty &&
      name.length <= 128 &&
      name.trim() == name &&
      !_unsafe.hasMatch(name) &&
      name.replaceAll(RegExp(r'[\s\u200c\u200d\ufe0f]'), '').isNotEmpty &&
      name.characters.length <= limit;

  Future<File> _file() async {
    final path = await _directory();
    if (path == null || path.isEmpty) throw const FileSystemException();
    final dir = await Directory(path).create(recursive: true);
    if (await FileSystemEntity.type(dir.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException();
    }
    return File.fromUri(dir.uri.resolve('player-names-v1.json'));
  }

  Future<Map<String, String>> _read(File file) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return {};
    if (type != FileSystemEntityType.file || await file.length() > _maxBytes) {
      throw const FormatException();
    }
    final json = jsonDecode(await file.readAsString());
    if (json is! Map<String, dynamic>) throw const FormatException();
    final names = <String, String>{};
    for (final entry in json.entries) {
      final name = entry.value;
      if (!validScope(entry.key) || name is! String || !valid(name)) {
        throw const FormatException();
      }
      names[entry.key] = name;
    }
    return names;
  }

  Future<void> load() async {
    if (ready || _working) return;
    _working = true;
    try {
      _names = await _read(await _file());
    } catch (_) {
      // Retry a locked phone on foreground. Never replace an unreadable index.
    } finally {
      _working = false;
    }
  }

  /// Empty restores the Bluetooth label. Recheck the chosen player after I/O.
  Future<bool> save(String scope, String name, bool Function() current) async {
    if (_working ||
        !ready ||
        !validScope(scope) ||
        (name.isNotEmpty && !valid(name)) ||
        !current()) {
      return false;
    }
    _working = true;
    try {
      final file = await _file();
      final next = await _read(file);
      if (next[scope] != _names![scope]) return false;
      if (name.isEmpty) {
        next.remove(scope);
      } else {
        next[scope] = name;
      }
      final bytes = utf8.encode(jsonEncode(next));
      if (bytes.length > _maxBytes || !current()) return false;
      // Stage in this folder so rename is atomic. Never reuse a file after a
      // crash or follow a pre-existing link to some other preference.
      final pending = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      await pending.create(exclusive: true);
      try {
        await pending.writeAsBytes(bytes, flush: true);
        if (!current()) return false;
        await pending.rename(file.path);
        _names = next;
        return true;
      } finally {
        if (await pending.exists()) await pending.delete();
      }
    } catch (_) {
      return false;
    } finally {
      _working = false;
    }
  }
}
