import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show min, max;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

part 'cover_links.dart';
part 'artwork_bookmark.dart';
part 'personal_previews.dart';

// These indexes are replaced during long syncs. A phone can be unplugged
// or the app stopped mid-write. Only expose the complete new snapshot.
// Callers serialize writes (including Clear covers) on CoverStore._writes.
Future<void> _replaceCoverIndex(File target, List<int> data) async {
  final tmp = File('${target.path}.tmp');
  for (final f in [target, tmp]) {
    final type = await FileSystemEntity.type(f.path, followLinks: false);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.notFound) {
      throw const FileSystemException('Cover index storage unavailable');
    }
  }
  await tmp.writeAsBytes(data, flush: true);
  await tmp.rename(target.path);
}

/// Only small, verified JPEGs. The cache contains no titles, commands, URIs,
/// raw Bluetooth identifiers, directory paths or transcripts. Native bridges
/// provide private storage excluded from backup and the old purgeable cache.
class CoverStore {
  CoverStore(this.directory, {this.previousDirectory, this.limit = imageLimit})
    : assert(limit > 0);
  // A full Songs pass can exceed 4,096 pictures before reaching playlists.
  // Allow more small thumbnails inside the old worst-case compressed JPEG
  // budget. No decoded pictures live here. Count each scoped JPEG only once.
  static const imageLimit = 8192;
  static const imageBytesLimit = 16 * 1024 * 1024;
  static const linkLimit = 32768;
  final Future<String?> Function() directory;
  final Future<String?> Function()? previousDirectory;
  final int limit;
  // A filtered result, All songs and multiple playlists can show one JPEG.
  // Bound the distinct scoped images and the row files separately. Keeping
  // the old file format preserves existing previews and isolates corruption.
  // Retain older duplicate slot files on upgrade as well as the shared
  // content-addressed files used by new playlist and song associations.
  int get _rowLimit => max(limit, min(limit * 4, imageLimit * 3 ~/ 2));
  static final _scope = RegExp(r'^[a-f0-9]{32}$');
  static final _hash = RegExp(r'^[a-f0-9]{64}$');
  static final _name = RegExp(
    r'^([a-f0-9]{32}-[a-f0-9]{64})-([a-f0-9]{64})\.jpg$',
  );
  static final _legacy = RegExp(r'^[a-f0-9]{64}\.jpg$');
  final _items = <String, ({String hash, Uint8List bytes})>{};
  final _images = <(String, String), Set<String>>{};
  int _imageBytes = 0;
  Directory? _disk;
  Future<void>? _started;
  bool _restoring = false;
  final _pendingReferences = <String, String>{};
  final _pendingLinks = <String, String>{};
  final _links = _CoverLinks();
  final _bookmarks = _ArtworkBookmarks();
  final _personal = _PersonalPreviews();
  int _linkTicket = 0;
  bool _savingLinks = false;
  Future<void> _writes = Future.value();
  int _generation = 0;
  int get length => _items.length;
  int get personalCount => _personal.length;
  static const personalLimit = _PersonalPreviews.limit;
  bool get hasCovers => length > 0 || personalCount > 0;

  // Pictures chosen in Files cannot become provider hints, byte sources
  // for GET_ARTWORK or references for another row with the same title.
  Uint8List? personal(String id) => _personal.lookup(id);

  bool personalForSongs(String id) => _personal.forSongs(id);

  Future<bool> setPersonal(
    String id,
    Uint8List? png,
    bool Function() current, {
    bool forSongs = false,
  }) {
    final generation = _generation;
    final ready = start();
    final result = _writes.then((_) async {
      await ready;
      final dir = _disk;
      bool active() => generation == _generation && current();
      if (dir == null || !active()) return false;
      return _personal.update(dir, id, png, active, forSongs: forSongs);
    });
    _writes = result.then<void>((_) {}, onError: (Object _) {});
    if (png == null) return result;
    // A personal image may be the only picture on this player. Include
    // this view write in the save receipt. An immediate reopen and Clear
    // must not race the old instance's still-pending index replacement.
    _saveViews();
    final saved = _writes;
    return result.then((ok) async {
      await saved;
      return ok && generation == _generation;
    });
  }

  // Count distinct JPEGs, not rows. A thumbnail and a larger detail preview
  // can differ, and a failed write only leaves the image in this process.
  final _onDisk = <String>{};
  int get savedCount => _onDisk.map((id) => _items[id]!.hash).toSet().length;
  bool get hasTemporary => _onDisk.length < _items.length || _links.dirty;
  // A successful disk write does not guarantee indefinite retention.
  // Include cold starts where an older image has already been displaced.
  bool get nearCapacity =>
      _images.length >= limit ||
      _imageBytes + 4096 > imageBytesLimit ||
      _items.length >= _rowLimit ||
      _links.full;

  // Only called with a checked scope-slot ID. Recency follows verified
  // source references, never widget rebuilds or speculative cache lookups.
  void _put(String id, String key, Uint8List bytes) {
    final scope = id.substring(0, 32);
    final prior = _items.remove(id);
    if (prior != null && prior.hash != key) {
      _unlink(id, prior.hash, prior.bytes.length);
    }
    final existing = _images.remove((scope, key));
    if (existing == null) _imageBytes += bytes.length;
    final rows = existing ?? <String>{};
    rows.remove(id);
    if (rows.isNotEmpty) bytes = _items[rows.first]!.bytes;
    rows.add(id);
    _images[(scope, key)] = rows;
    _items[id] = (hash: key, bytes: bytes);
  }

  void _unlink(String id, String key, int size) {
    final image = (id.substring(0, 32), key);
    final rows = _images[image]!..remove(id);
    if (rows.isEmpty) {
      _images.remove(image);
      _imageBytes -= size;
    }
    _onDisk.remove(id);
  }

  List<(String, String)> _trim() {
    final stale = <(String, String)>[];
    void remove(String id) {
      final entry = _items.remove(id)!;
      _unlink(id, entry.hash, entry.bytes.length);
      stale.add((id, entry.hash));
    }

    while (_images.length > limit || _imageBytes > imageBytesLimit) {
      for (final id in _images.values.first.toList()) {
        remove(id);
      }
    }
    // Repeated references must never displace an unrelated, unique image.
    while (_items.length > _rowLimit) {
      remove(
        _items.keys.firstWhere(
          (id) => _images[(id.substring(0, 32), _items[id]!.hash)]!.length > 1,
        ),
      );
    }
    return stale;
  }

  // Use only identities from the same installed player and top-level section.
  // A changed position or a different full source label misses on purpose.
  static String slot(String section, Map<String, dynamic> row) {
    final key = row['rowKey'];
    final p = row['position'];
    if (!const {'Playlists', 'Artists', 'Albums', 'Songs'}.contains(section) ||
        key is! String ||
        !_scope.hasMatch(key) ||
        p is! int ||
        p < 0) {
      return '';
    }
    return sha256.convert(utf8.encode('$section:$p:$key')).toString();
  }

  // A song in one playlist cannot lend an image to a same-named song in
  // another playlist. Without a position the live image hash still works.
  static String playlistTrackSlot(String playlist, Map<String, dynamic> row) {
    if (!_hash.hasMatch(playlist) ||
        row['playable'] != true ||
        row['browsable'] != false) {
      return '';
    }
    final song = slot('Songs', row);
    if (song.isEmpty) return '';
    return sha256.convert(utf8.encode('playlist:$playlist:$song')).toString();
  }

  // A list thumbnail and the larger header are encoded differently. Keep
  // both so that scrolling the list again doesn't evict the detail image.
  // A changed list image must not inherit an old header, even at the same
  // position with the same title. Empty keys are common on clipped rows.
  String detailSlot(String scope, String slot, String thumbnailKey) {
    if (!_scope.hasMatch(scope) || !_hash.hasMatch(slot)) return '';
    final key = thumbnailKey.isEmpty
        ? _slotHash(scope, slot) ?? ''
        : thumbnailKey;
    if (key.isNotEmpty && !_hash.hasMatch(key)) return '';
    return sha256.convert(utf8.encode('detail:$slot:$key')).toString();
  }

  Uint8List? lookup(String scope, String key, {String slot = ''}) {
    if (!_scope.hasMatch(scope)) return null;
    if (key.isEmpty) {
      if (!_hash.hasMatch(slot)) return null;
      final saved = _slotHash(scope, slot);
      return saved == null || saved.isEmpty ? null : lookup(scope, saved);
    }
    if (!_hash.hasMatch(key)) return null;
    final rows = _images[(scope, key)];
    return rows == null ? null : _items[rows.first]!.bytes;
  }

  // A clipped Apple Music row can omit the picture on a later pass.
  // Only return the original provider key for this player's exact numbered
  // Songs row. Personal art, header images and page hints are not candidates.
  String? songPreviewKey(String scope, Map<String, dynamic> row) {
    if (!_scope.hasMatch(scope) ||
        row.containsKey('thumbKey') ||
        row.containsKey('thumb') ||
        row['playable'] != true ||
        row['browsable'] != false) {
      return null;
    }
    final id = slot('Songs', row);
    if (id.isEmpty) return null;
    final key = _slotHash(scope, id);
    return key != null && lookup(scope, key) != null ? key : null;
  }

  String? _slotHash(String scope, String slot) =>
      _links.lookup(scope, slot) ?? _items['$scope-$slot']?.hash;

  // A verified row may share its picture with thousands of recordings.
  // Persist the JPEG once, then store only a scoped slot-to-image proof.
  // Old files with an embedded slot remain readable after an upgrade.
  void acceptPreview(
    String scope,
    String key,
    String encoded, {
    String slot = '',
  }) {
    if (!_scope.hasMatch(scope) || !_hash.hasMatch(key)) return;
    if (!_hash.hasMatch(slot)) {
      accept(scope, key, encoded);
      return;
    }
    final id = '$scope-$slot';
    _pendingLinks.remove(id);
    final known = _images[(scope, key)]?.firstOrNull;
    if (known == null) {
      accept(scope, key, encoded);
    } else {
      // Referencing an existing image refreshes the same physical file.
      accept(scope, key, '', slot: known.substring(33));
    }
    // A new key without verified bytes hides an old picture on the live
    // row. Only verified bytes may replace a saved offline association.
    if (lookup(scope, key) == null) {
      if (_restoring && encoded.isEmpty && _pendingLinks.length < _rowLimit) {
        _pendingLinks[id] = key;
      }
      return;
    }
    _links.note(scope, slot, key);
    if (_links.dirty) _saveLinks();
  }

  void _saveLinks() {
    if (_savingLinks) return;
    _savingLinks = true;
    final ticket = ++_linkTicket;
    final ready = start();
    _writes = _writes.then((_) async {
      try {
        await ready;
        if (ticket != _linkTicket || _disk == null) return;
        await _links.save(_disk!);
      } finally {
        if (ticket == _linkTicket) _savingLinks = false;
      }
    });
  }

  // A phone holds more images than it can name in one request. A page hint
  // selects only images already verified for this player. It
  // cannot supply bytes, identify a row for display or authorize a tap.
  final _pages = <String, List<String>>{};
  // On return Apple can omit the row numbers on any page.
  // Keep only ordered, scoped hashes for display. An empty list records
  // conflicting observations and may never supply a cover.
  final _views = <String, ({List<String> slots, String encoded})>{};
  int _viewBytes = 1;
  bool _hasConflicts = false;

  // A later page without positions also depends on its earlier pages.
  // Consult the current index even when disk restore finishes after the UI
  // has already accepted a new page.
  bool conflictsThrough(Map<String, int> starts, int row) =>
      _hasConflicts &&
      starts.entries.any(
        (entry) =>
            entry.value <= row && _views[entry.key]?.slots.isEmpty == true,
      );
  // Each five-row page usually adds four songs and needs separate proofs
  // for Back and for scrolling. Allow 2,048 rows of this size, still under
  // the original file budget even when a source returns wider pages.
  static const _maxViews = 1024;
  static const _maxViewBytes = 896 * 1024;
  int _viewRevision = 0;
  int _savedViewRevision = 0;

  String viewKey(String scope, String signature) {
    if (!_scope.hasMatch(scope) || !_hash.hasMatch(signature)) return '';
    return sha256.convert(utf8.encode('view:1:$scope:$signature')).toString();
  }

  String viewSlot(
    String key,
    int index,
    int length, {
    bool unnumbered = false,
  }) {
    final slots = _views[key]?.slots;
    if (!_hash.hasMatch(key) ||
        length < 2 ||
        length > 50 ||
        index < 0 ||
        index >= length) {
      return '';
    }
    if (slots != null) return length == slots.length ? slots[index] : '';
    // Neither visit had positions. A view hash commits to the player, parent,
    // boundaries and every full label in order. Use it for the JPEG only.
    // Never bypass a known position conflict (an empty list above).
    return unnumbered ? _openingSlot(key, index) : '';
  }

  String _openingSlot(String key, int index) =>
      sha256.convert(utf8.encode('preview:1:$key:$index')).toString();

  // A view first observed without positions can subsequently regain them.
  // Keep the unnumbered JPEG as a display fallback for the exact same view.
  // Never copy its association into a numbered row, where another viewport
  // could reuse it without verifying all its neighbours.
  String previousOpeningSlot(String key, int index, int length, String slot) {
    final slots = _views[key]?.slots;
    if (slots == null ||
        slots.length != length ||
        index < 0 ||
        index >= slots.length ||
        slots[index] != slot) {
      return '';
    }
    return _openingSlot(key, index);
  }

  void rememberView(String key, List<String> slots) {
    if (!_hash.hasMatch(key) ||
        slots.length < 2 ||
        slots.length > 50 ||
        !slots.every(_hash.hasMatch) ||
        slots.toSet().length != slots.length) {
      return;
    }
    final old = _views[key];
    if (old != null) {
      if (old.slots.isEmpty) return;
      if (old.slots.join() == slots.join()) {
        // Keep a reconfirmed page recent without rewriting the index.
        _views.remove(key);
        _views[key] = old;
        return;
      }
    }
    _putView(key, old == null ? List.unmodifiable(slots) : const []);
    _viewRevision++;
    if (_started != null) _saveViews();
  }

  void _putView(String key, List<String> slots) {
    final old = _views.remove(key);
    if (old != null) _viewBytes -= old.encoded.length + 1;
    if (slots.isEmpty) _hasConflicts = true;
    // Only validated ASCII hashes. Compute each proof once, not once per
    // visible page. Count one separator per entry and the final brace.
    final encoded = '"$key":${jsonEncode([_viewDigest(key, slots), ...slots])}';
    _views[key] = (slots: slots, encoded: encoded);
    _viewBytes += encoded.length + 1;
    while (_views.length > _maxViews || _viewBytes > _maxViewBytes) {
      final victim = _views.keys
          .where((k) => _views[k]!.slots.isNotEmpty)
          .firstOrNull;
      // A full index of conflict markers cannot accept a new association.
      _viewBytes -= _views.remove(victim ?? key)!.encoded.length + 1;
    }
  }

  File _viewFile(Directory dir) =>
      File.fromUri(dir.uri.resolve('cover-views-v1.json'));

  String _viewDigest(String id, List<String> slots) =>
      sha256.convert(utf8.encode('slots:1:$id:${slots.join()}')).toString();

  void _saveViews() {
    if (_savedViewRevision == _viewRevision) return;
    final generation = _generation;
    final ready = start();
    _writes = _writes.then((_) async {
      await ready;
      final dir = _disk;
      if (generation != _generation ||
          dir == null ||
          _savedViewRevision == _viewRevision ||
          !hasCovers) {
        return;
      }
      try {
        final revision = _viewRevision;
        await _replaceCoverIndex(
          _viewFile(dir),
          utf8.encode('{${_views.values.map((v) => v.encoded).join(',')}}'),
        );
        if (generation == _generation) _savedViewRevision = revision;
      } on FileSystemException {
        // The JPEGs and numbered list remain usable without this index.
      }
    });
  }

  Future<void> _restoreViews(Directory dir, int generation) async {
    final file = _viewFile(dir);
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await file.length() > _maxViewBytes) {
        return;
      }
      final data = jsonDecode(await file.readAsString());
      if (_generation != generation ||
          data is! Map ||
          data.length > _maxViews) {
        return;
      }
      final restored = <String, List<String>>{};
      for (final entry in data.entries) {
        final raw = entry.value;
        if (!_hash.hasMatch(entry.key) ||
            raw is! List ||
            raw.isEmpty ||
            raw.length == 2 ||
            raw.length > 51 ||
            !raw.every((v) => v is String && _hash.hasMatch(v))) {
          continue;
        }
        final slots = raw.skip(1).cast<String>().toList();
        if (slots.toSet().length != slots.length ||
            raw.first != _viewDigest(entry.key, slots)) {
          continue;
        }
        restored[entry.key] = slots;
      }
      // Keep pages received during a slow startup newer than disk pages.
      // Resolve conflicts before admitting either copy into the bounded map.
      for (final fresh in _views.entries) {
        final saved = restored.remove(fresh.key);
        final slots = fresh.value.slots;
        if (saved != null && saved.join() != slots.join()) {
          restored[fresh.key] = const [];
          _viewRevision++;
        } else {
          restored[fresh.key] = slots;
        }
      }
      _views.clear();
      _viewBytes = 1;
      restored.forEach(_putView);
    } catch (_) {
      // Never try a partial or corrupt identity.
    }
  }

  int _pageRevision = 0;
  int _savedPageRevision = 0;
  // A single Songs list can span 449 viewports. Retain its two directions
  // and room for other sections without enlarging any Bluetooth request.
  int get _maxPages => max(128, min(1024, limit ~/ 4));
  static const _maxPageImages = 51; // A header and at most 50 rows.
  int get _maxHintsBytes => max(200 * 1024, _maxPages * 1050);
  static final _prefix = RegExp(r'^[0-9a-f]{16}$');

  static String _pageKey(String scope, String group, int page) {
    if (!_scope.hasMatch(scope) ||
        page < 0 ||
        page > 10000 ||
        !(_hash.hasMatch(group) ||
            const {
              'Playlists',
              'Artists',
              'Albums',
              'Songs',
            }.contains(group))) {
      return '';
    }
    return sha256.convert(utf8.encode('page:$scope:$group:$page')).toString();
  }

  List<String> known(
    String scope, {
    String group = '',
    int page = 0,
    bool albumTracks = false,
  }) {
    if (!_scope.hasMatch(scope)) return [];
    final available = _images.keys
        .toList()
        .reversed
        .where((e) => e.$1 == scope)
        .map((e) => e.$2.substring(0, 16))
        .toSet();
    // Numbered album pages usually have one header or no pictures. Keep
    // its saved detail ahead of unrelated covers even after index eviction.
    // A missing hint only costs a fresh preview, never a row or a command.
    final limit = albumTracks ? 8 : 96;
    final detail = albumTracks ? detailSlot(scope, group, '') : '';
    final header = detail.isEmpty ? null : _slotHash(scope, detail);
    if (page < 0 || page > 10000) return available.take(limit).toList();
    // Repeated reads need only the requested viewport and its neighbours.
    // Padding each hit to 96 used several more Bluetooth writes per page.
    // Keep the recent fallback for unseen pages or missing local images.
    final current = _pages[_pageKey(scope, group, page)];
    final preferred = <String>{
      if (header != null) header.substring(0, 16),
      ...?current?.where(available.contains),
      for (final n in [page - 1, page + 1])
        ...?_pages[_pageKey(scope, group, n)]?.where(available.contains),
    };
    if (current == null ||
        current.isEmpty ||
        !current.every(available.contains)) {
      preferred.addAll(available.take(limit));
    }
    return preferred.take(limit).toList();
  }

  void rememberPage(
    String scope,
    String group,
    int page,
    Iterable<String> keys,
  ) {
    final id = _pageKey(scope, group, page);
    if (id.isEmpty) return;
    final hits = <String>{
      for (final key in keys.take(_maxPageImages))
        if (_hash.hasMatch(key) && lookup(scope, key) != null)
          key.substring(0, 16),
    };
    if (hits.isEmpty) return;
    _saveViews();
    final old = _pages.remove(id);
    // The two sweeps often supply different parts of a Songs viewport.
    // Keep extras only with overlap. These short prefixes are transfer
    // hints only and known() filters out every evicted or foreign JPEG.
    if (group == 'Songs' && old != null && old.any(hits.contains)) {
      for (final prefix in old) {
        if (hits.length >= _maxPageImages) break;
        hits.add(prefix);
      }
    }
    _pages[id] = hits.toList();
    if (_pages.length > _maxPages) _pages.remove(_pages.keys.first);
    if (old == null || hits.length != old.length || !hits.containsAll(old)) {
      _pageRevision++;
    }
    if (_savedPageRevision == _pageRevision) return;
    final generation = _generation;
    final ready = start();
    _writes = _writes.then((_) async {
      await ready;
      final dir = _disk;
      // A burst of pages needs only one write of the latest index. If
      // storage was unavailable, retry on a later verified page.
      if (generation != _generation ||
          dir == null ||
          _savedPageRevision == _pageRevision) {
        return;
      }
      try {
        final revision = _pageRevision;
        await _replaceCoverIndex(
          _pageFile(dir),
          utf8.encode(jsonEncode(_pages)),
        );
        if (generation == _generation) _savedPageRevision = revision;
      } on FileSystemException {
        // A failed hint write only costs bandwidth on a future visit.
      }
    });
  }

  File _pageFile(Directory dir) =>
      File.fromUri(dir.uri.resolve('cover-pages-v1.json'));

  Future<void> _restorePages(Directory dir, int generation) async {
    final file = _pageFile(dir);
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await file.length() > _maxHintsBytes) {
        return;
      }
      final data = jsonDecode(await file.readAsString());
      if (generation != _generation ||
          data is! Map ||
          data.length > _maxPages) {
        return;
      }
      final recent = Map.of(_pages);
      _pages.clear();
      for (final entry in data.entries) {
        final values = entry.value;
        if (recent.containsKey(entry.key) ||
            !_hash.hasMatch(entry.key) ||
            values is! List ||
            values.length > _maxPageImages ||
            !values.every((v) => v is String && _prefix.hasMatch(v))) {
          continue;
        }
        _pages[entry.key] = values.cast<String>().toList();
      }
      _pages.addAll(recent);
      while (_pages.length > _maxPages) {
        _pages.remove(_pages.keys.first);
      }
    } catch (_) {
      // Unreadable or incomplete hints never invalidate saved JPEGs.
    }
  }

  // The companion emits baseline JPEG, 1 or 3 components. Check the dimensions
  // before asking a mobile decoder to allocate memory, even on a cache hit.
  static bool _valid(String key, Uint8List b) {
    if (!_hash.hasMatch(key) ||
        b.length < 24 ||
        b.length > 4096 ||
        b[0] != 0xff ||
        b[1] != 0xd8 ||
        b[b.length - 2] != 0xff ||
        b.last != 0xd9 ||
        sha256.convert(b).toString() != key) {
      return false;
    }
    int word(int i) => (b[i] << 8) | b[i + 1];
    var start = false;
    for (int i = 2; i + 4 <= b.length - 2;) {
      if (b[i] != 0xff) return false;
      final marker = b[i + 1];
      final size = word(i + 2);
      if (size < 2 || i + 2 + size > b.length - 2) return false;
      if (marker == 0xc0) {
        if (start || size < 11 || b[i + 4] != 8) return false;
        final height = word(i + 5), width = word(i + 7), channels = b[i + 9];
        if (width < 1 ||
            width > 128 ||
            height != width ||
            (channels != 1 && channels != 3) ||
            size != 8 + 3 * channels) {
          return false;
        }
        start = true;
      } else if (marker == 0xda) {
        return start && size >= 8 && i + 2 + size < b.length - 2;
      } else if (marker != 0xdb &&
          marker != 0xc4 &&
          marker != 0xdd &&
          marker != 0xfe &&
          (marker < 0xe0 || marker > 0xef)) {
        return false;
      }
      i += size + 2;
    }
    return false;
  }

  // Share a single directory lookup across a page of covers. A missing
  // directory at startup can be temporary (for example, a locked phone).
  Future<void> start() => _started ??= _load();

  // An app restored for Bluetooth may start while iOS protects these
  // files. Join any outstanding directory check before retrying. A
  // healthy cache never needs to be scanned again on foreground.
  Future<bool> retryUnavailable() async {
    if (_restoring) await _started;
    if (_disk != null) return false;
    await start();
    return _disk != null;
  }

  Future<void> _load() async {
    _restoring = true;
    await _restore(_generation);
    _restoring = false;
    if (_disk == null) _started = null;
    // A restored native snapshot may reference a JPEG that is still on
    // disk under another row. Bind it only after the verified bytes are
    // available. A newer payload or a clear has already removed its entry.
    final links = Map.of(_pendingLinks);
    _pendingLinks.clear();
    for (final entry in links.entries) {
      final scope = entry.key.substring(0, 32);
      if (lookup(scope, entry.value) != null) {
        _links.note(scope, entry.key.substring(33), entry.value);
      }
    }
    if (links.isNotEmpty && _disk != null && _links.dirty) _saveLinks();
    final pending = Map.of(_pendingReferences);
    _pendingReferences.clear();
    for (final entry in pending.entries) {
      final scope = entry.key.substring(0, 32);
      if (lookup(scope, entry.value) != null) {
        accept(scope, entry.value, '', slot: entry.key.substring(33));
      }
    }
  }

  Future<Directory?> _previous(Directory dir) async {
    final path = await previousDirectory?.call();
    if (path == null ||
        path.isEmpty ||
        path == dir.path ||
        !Directory(path).isAbsolute ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.directory) {
      return null;
    }
    return Directory(path);
  }

  // Both locations are private to the app on the same volume. Move only
  // recognized files. A process exit leaves each file in exactly one place,
  // and a newer recording in this directory always takes precedence.
  Future<void> _upgrade(Directory dir, int generation) async {
    if (previousDirectory == null) return;
    try {
      final old = await _previous(dir);
      if (old == null || generation != _generation) return;
      final files = await _files(old);
      final existing = files.isEmpty
          ? const <(File, DateTime)>[]
          : await _files(dir);
      final slots = {
        for (final (file, _) in existing)
          _name.firstMatch(file.uri.pathSegments.last)?[1],
      };
      files.sort((a, b) => b.$2.compareTo(a.$2));
      for (final (file, _) in files) {
        if (generation != _generation) return;
        final name = file.uri.pathSegments.last;
        final match = _name.firstMatch(name);
        if (match == null) continue;
        try {
          final destination = File.fromUri(dir.uri.resolve(name));
          if (slots.contains(match[1]) ||
              await file.length() > 4096 ||
              !_valid(match[2]!, await file.readAsBytes())) {
            await _deleteIfPresent(file);
            continue;
          }
          if (generation != _generation) return;
          if (await FileSystemEntity.type(
                destination.path,
                followLinks: false,
              ) ==
              FileSystemEntityType.notFound) {
            await file.rename(destination.path);
            slots.add(match[1]);
          }
        } on FileSystemException {
          // A purged entry must not hide other covers.
        }
      }
      final hints = _pageFile(old);
      if (generation == _generation &&
          await FileSystemEntity.type(hints.path, followLinks: false) ==
              FileSystemEntityType.file) {
        final target = _pageFile(dir);
        if (await hints.length() <= _maxHintsBytes &&
            await FileSystemEntity.type(target.path, followLinks: false) ==
                FileSystemEntityType.notFound) {
          await hints.rename(target.path);
        } else {
          await _deleteIfPresent(hints);
        }
      }
    } catch (_) {
      // Availability of the previous cache never gates the current store.
    }
  }

  Future<void> _restore(int generation) async {
    try {
      final path = await directory();
      if (path == null || path.isEmpty || !Directory(path).isAbsolute) return;
      final dir = await Directory(path).create(recursive: true);
      if (await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.directory) {
        return;
      }
      await _upgrade(dir, generation);
      final files = await _files(dir);
      _disk = dir;
      await _bookmarks.load(dir, () => generation == _generation);
      files.sort((a, b) => b.$2.compareTo(a.$2));
      final restored = <String, ({String hash, Uint8List bytes})>{};
      // Read a small batch at a time so a full offline library doesn't
      // serialize thousands of opens. Commit in timestamp order, independent
      // of completion order. A damaged newer file must not hide a valid one.
      const batch = 8;
      for (var i = 0; i < files.length; i += batch) {
        if (_generation != generation) return;
        final end = min(files.length, i + batch);
        final data = await Future.wait([
          for (var j = i; j < end; j++) _readPicture(files[j].$1),
        ]);
        for (var j = i; j < end; j++) {
          if (_generation != generation) return;
          final file = files[j].$1;
          final match = _name.firstMatch(file.uri.pathSegments.last);
          final bytes = data[j - i];
          // An I/O failure can be temporary. Leave that file alone.
          if (bytes == null) continue;
          if (match == null ||
              restored.containsKey(match[1]) ||
              restored.length >= _rowLimit ||
              !_valid(match[2]!, bytes)) {
            try {
              await file.delete();
            } on FileSystemException {
              // Skip missing, damaged or excess cache entries.
            }
            continue;
          }
          restored[match[1]!] = (hash: match[2]!, bytes: bytes);
        }
      }
      if (_generation != generation) return;
      // Do not let a slow directory read replace a new cover or change its age.
      final fresh = Map.of(_items);
      _items.clear();
      _images.clear();
      _imageBytes = 0;
      final stale = <File>[];
      for (final id in restored.keys.toList().reversed) {
        final value = restored[id]!;
        if (fresh.containsKey(id)) {
          if (fresh[id]!.hash == value.hash) {
            _onDisk.add(id);
          } else {
            stale.add(_file(dir, id, value.hash));
          }
        } else {
          _put(id, value.hash, value.bytes);
          _onDisk.add(id);
        }
      }
      for (final entry in fresh.entries) {
        _put(entry.key, entry.value.hash, entry.value.bytes);
      }
      for (final (id, hash) in _trim()) {
        stale.add(_file(dir, id, hash));
      }
      for (final file in stale) {
        if (_generation != generation) break;
        await _deleteIfPresent(file);
      }
      if (_generation == generation) await _personal.load(dir);
      if (_generation == generation) await _links.load(dir);
      if (_generation == generation) await _restoreViews(dir, generation);
      if (_generation == generation) await _restorePages(dir, generation);
    } catch (_) {
      // Missing native support or a storage problem leaves a memory cache.
    }
  }

  File _file(Directory dir, String id, String hash) =>
      File.fromUri(dir.uri.resolve('$id-$hash.jpg'));

  Future<void> _deleteIfPresent(File file) async {
    if (await file.exists()) await file.delete();
  }

  Future<Uint8List?> _readPicture(File file) async {
    try {
      if (await file.length() > 4096) return Uint8List(0);
      return await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  Future<List<(File, DateTime)>> _files(Directory dir) async {
    final files = <(File, DateTime)>[];
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File) continue;
      final name = file.uri.pathSegments.last;
      if (!_name.hasMatch(name) && !_legacy.hasMatch(name)) continue;
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.file) {
        files.add((file, stat.modified));
      }
    }
    return files;
  }

  void accept(String scope, String key, String encoded, {String slot = ''}) {
    if (!_scope.hasMatch(scope) || !_hash.hasMatch(key)) return;
    final id = '$scope-${_hash.hasMatch(slot) ? slot : key}';
    _pendingReferences.remove(id);
    final current = _items[id];
    if (current != null && current.hash == key) {
      _put(id, key, current.bytes);
      if (!_onDisk.contains(id)) _save(id, key, const []);
      return;
    }
    var bytes = lookup(scope, key);
    if (bytes == null) {
      if (encoded.isEmpty) {
        if (_restoring &&
            _hash.hasMatch(slot) &&
            _pendingReferences.length < _rowLimit) {
          _pendingReferences[id] = key;
        }
        return;
      }
      if (encoded.length > 5500) return;
      try {
        bytes = base64Decode(encoded);
      } on FormatException {
        return;
      }
      if (!_valid(key, bytes)) return;
    }
    _put(id, key, bytes);
    final obsolete = <(String, String)>[
      if (current != null) (id, current.hash),
      ..._trim(),
    ];
    _save(id, key, obsolete);
  }

  // A fresh, verified reference can reattempt a failed write without another
  // transfer. Never retry over Bluetooth or persist a superseded generation.
  void _save(String id, String key, List<(String, String)> obsolete) {
    final generation = _generation;
    final ready = start();
    _writes = _writes.then((_) async {
      try {
        await ready;
        final dir = _disk;
        if (generation != _generation || dir == null) return;
        for (final (stale, hash) in obsolete) {
          await _deleteIfPresent(_file(dir, stale, hash));
        }
        final entry = _items[id];
        if (generation == _generation &&
            entry?.hash == key &&
            !_onDisk.contains(id)) {
          if (!await dir.exists()) {
            _onDisk.clear();
            await dir.create(recursive: true);
          }
          await _file(dir, id, key).writeAsBytes(entry!.bytes);
          if (generation == _generation && _items[id]?.hash == key) {
            _onDisk.add(id);
          }
        }
      } catch (_) {
        // Disk errors must never make a music action fail.
      }
    });
  }

  // Recheck disk entries on demand, away from the BLE path.
  Future<void> checkSaved() async {
    final generation = _generation;
    await _writes;
    final dir = _disk;
    if (dir == null || generation != _generation || _onDisk.isEmpty) return;
    final missing = <String, String>{};
    for (final id in _onDisk.toList()) {
      if (generation != _generation) return;
      final item = _items[id];
      if (item == null) continue;
      try {
        final file = _file(dir, id, item.hash);
        if (await FileSystemEntity.type(file.path, followLinks: false) ==
                FileSystemEntityType.file &&
            await file.length() == item.bytes.length &&
            sha256.convert(await file.readAsBytes()).toString() == item.hash) {
          continue;
        }
      } on FileSystemException {
        // A missing or unreadable file is no longer a confirmed save.
      }
      missing[id] = item.hash;
    }
    if (generation != _generation) return;
    for (final e in missing.entries) {
      if (_items[e.key]?.hash == e.value) _onDisk.remove(e.key);
    }
  }

  Future<void> get settled => _writes;

  Future<void> clear() {
    // Begin restoration with the previous generation even before first use.
    final ready = start();
    _generation++;
    _linkTicket++;
    _savingLinks = false;
    _links.clear();
    _bookmarks._entries.clear();
    _personal.reset();
    _pendingLinks.clear();
    _pendingReferences.clear();
    _onDisk.clear();
    _items.clear();
    _images.clear();
    _imageBytes = 0;
    _pages.clear();
    _pageRevision = _savedPageRevision = 0;
    _views.clear();
    _viewBytes = 1;
    _hasConflicts = false;
    _viewRevision = _savedViewRevision = 0;
    final task = _writes.then((_) async {
      await ready;
      final dir = _disk;
      if (dir == null) {
        if (previousDirectory != null) {
          throw const FileSystemException('Storage unavailable');
        }
        return;
      }
      Future<void> removeFrom(Directory folder) async {
        if (await FileSystemEntity.type(folder.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          return;
        }
        for (final (file, _) in await _files(folder)) {
          await _deleteIfPresent(file);
        }
        for (final file in [
          _pageFile(folder),
          _viewFile(folder),
          _CoverLinks.file(folder),
          _ArtworkBookmarks.file(folder),
          _ArtworkSongsFile.file(folder),
        ]) {
          await _deleteIfPresent(file);
          await _deleteIfPresent(File('${file.path}.tmp'));
        }
        await _personal.clearFiles(folder);
      }

      final old = await _previous(dir);
      if (old != null) await removeFrom(old);
      await removeFrom(dir);
    });
    // Report a failed clear to the caller while keeping future saves usable.
    _writes = task.catchError((Object _) {});
    return task;
  }
}
