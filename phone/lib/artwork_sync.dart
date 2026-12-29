part of 'remote.dart';

// A confirmation authorizes only one foreground visit to this player's
// Downloads. No stored progress, native snapshot or reconnect starts a job.
extension ArtworkSync on Remote {
  bool get _artworkAllowed =>
      !_disposed &&
      _foreground &&
      _tab == 1 &&
      _previews &&
      canWake &&
      can('canBrowse') &&
      assistedReady &&
      !_cancelling &&
      !mutationPending &&
      !_dispatchingMutation &&
      _lyricRequest == null &&
      textValue(state['sourceEpoch']).isNotEmpty &&
      RegExp(r'^[a-f0-9]{32}$').hasMatch(_coverScope);

  bool get syncingArtwork => _artworkSync != null;
  bool get offersArtworkSync => _artworkAllowed && !findingCovers;
  bool get canSyncArtwork =>
      offersArtworkSync && !busy && !savingSection && !libraryLoading;

  Object get artworkGesture => (
    _connectionGesture,
    _personalGrant,
    scope,
    _coverScope,
    sectionLocation,
    library['revision'],
    _readerLifetime,
    artworkBookmark,
  );
  ArtworkBookmark? get artworkBookmark => covers.artworkBookmark(_coverScope);
  ArtworkBookmark? get artworkProgress =>
      _artworkSync?.mark ??
      artworkBookmark ??
      (_artworkResult?.player == _coverScope ? _artworkResult?.mark : null);
  bool get artworkPaused => !syncingArtwork && artworkBookmark != null;
  bool get artworkTemporary =>
      _artworkResult?.player == _coverScope &&
      _artworkResult?.temporary == true;
  bool get artworkProgressTemporary {
    final job = _artworkSync ?? (artworkPaused ? _pausedSync : null);
    if (job != null) return job.player == _coverScope && job.progressTemporary;
    return _artworkResult?.player == _coverScope &&
        _artworkResult?.progressTemporary == true;
  }

  String get artworkActivity => _artworkSync?.activity ?? '';
  Iterable<Uint8List> get recentArtwork =>
      _artworkSync?.recent ?? const <Uint8List>[];
  String get artworkPauseReason =>
      artworkPaused && _pausedSync?.player == _coverScope
      ? _pausedSync?.pauseReason ?? ''
      : '';

  void _keepSyncVisible(bool enabled) {
    // Only a local foreground display request. No device setting or BLE
    // write, and no attempt to prevent a deliberate lock.
    if (bridge is NativeBridge) {
      unawaited(
        bridge
            .call('artworkScreen', {'active': enabled})
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
  }

  void _pauseArtwork() {
    final job = _artworkSync;
    if (job == null) return;
    _artworkSync = null;
    _libraryIntent = false;
    _forgetAppleStart();
    job.finish(false);
    job.cancelImages();
    _keepSyncVisible(false);
    // Stop can arrive synchronously from the first notification, before
    // loading the existing receipt. Never overwrite it with page zero.
    if (!job.prepared) return;
    _pausedSync = job;
    // The receipt is already available in memory. Only this exact Stop
    // may publish a later disk failure. A fresh Resume owns its own write.
    unawaited(
      covers.markArtwork(job.player, job.mark).then((saved) {
        if (_disposed ||
            !identical(_pausedSync, job) ||
            syncingArtwork ||
            _coverScope != job.player ||
            !artworkPaused) {
          return;
        }
        if (job.progressTemporary != !saved) {
          job.progressTemporary = !saved;
          _notifyCoverResult();
        }
      }),
    );
  }

  void stopArtworkSync() {
    if (!syncingArtwork) return;
    _pauseArtwork();
    _notifyCoverResult();
  }

  Future<bool> syncArtwork(Object gesture, {bool restart = false}) async {
    if (!canSyncArtwork || gesture != artworkGesture) return false;
    final player = _coverScope;
    final job = _artworkSync = _ArtworkSync(player, scope);
    _libraryIntent = false;
    _artworkResult = null;
    _forgetAppleStart();
    _keepSyncVisible(true);
    _notifyCoverResult();
    try {
      await covers.start();
      if (!job.active(this)) return false;
      final mark = restart ? null : artworkBookmark;
      final prior = _pausedSync;
      _pausedSync = null;
      if (mark != null) job.resume(this, mark, prior);
      job.prepared = true;
      if (!await job.run(this) || !job.active(this)) return false;
      await covers.settled;
      if (!job.active(this)) return false;
      final ok = await covers.markArtwork(player, null);
      if (!job.active(this)) return false;
      _artworkResult = (
        player: player,
        mark: job.mark,
        temporary: covers.hasTemporary,
        progressTemporary: !ok,
      );
      _artworkSync = null;
      _libraryIntent = false;
      _keepSyncVisible(false);
      _notifyCoverResult();
      return true;
    } finally {
      if (identical(_artworkSync, job)) stopArtworkSync();
    }
  }
}

// These records intentionally contain no action IDs. Only a newly opened
// list with a unique title, numbered row and matching identity can be used
// to request a folder. A song can only supply a local filter term.
typedef _ArtFolder = ({String title, String slot, bool missing});

// A return pass can only read a new window in the same collection, through
// the current scroll control. Keep the controls only to reject reuse.
class _ArtworkReturn {
  _ArtworkReturn(_LibraryRun source)
    : revision = source.frame['revision'] as String,
      _seen = {
        source._first['revision'],
        source.frame['revision'],
        source._first['parent'],
        source._first['backId'],
        source.frame['parent'],
        source.frame['previousId'],
        source.frame['backId'],
        for (final item in source.rows) item['id'],
        for (final item in source._live) item['id'],
      };

  final Set<Object?> _seen;
  String revision;

  bool _fresh(_LibraryRun live, Json page, List<Json> window) {
    if (live.frame['revision'] != revision ||
        !live._sameCollection(page) ||
        page['scopeSource'] != Remote.appleMusic ||
        page['scopeEpoch'] != live.frame['scopeEpoch'] ||
        page['requestedParent'] != live.frame['previousId'] ||
        page['page'] != live.page - 1 ||
        page['nextPage'] != live.page ||
        page['atEnd'] == true ||
        page['appleSongQuery'] != null ||
        page['albumTracks'] == true ||
        page.containsKey('playlistCheckRevision') ||
        !_seen.add(page['revision'])) {
      return false;
    }
    if (window.isEmpty || live._live.isEmpty) return false;
    for (final id in [
      page['parent'],
      page['backId'],
      if (page['previousId'] != null) page['previousId'],
      for (final row in window) row['id'],
    ]) {
      if (!_LibraryRun._controlId(id) || !_seen.add(id)) return false;
    }
    revision = page['revision'] as String;
    return true;
  }
}

// Apple Music may clip different rows on the two trips past its mini
// player. Keep their numbered display records separate from the live
// library. These records never supply a row ID or authorize an action.
class _ArtworkSongs extends _ArtworkReturn {
  _ArtworkSongs(super.source)
    : rows = [for (final item in source.rows) _entry(item)],
      at = Map.of(source._positions);

  final List<Json> rows;
  final Map<int, int> at;
  final Set<int> changedPictures = {};

  static Json _entry(Json row) => {
    for (final name in [
      'position',
      'rowKey',
      'title',
      'subtitle',
      'playable',
      'browsable',
      'thumbKey',
    ])
      if (row.containsKey(name)) name: row[name],
  };

  // Each earlier viewport must answer exactly the outstanding scroll,
  // advance towards the top and agree at every shared position. A return-
  // only row must sit between two matching numbered anchors. Never align
  // by visible label, relative row number or the expected number of songs.
  bool check(_LibraryRun live, Json page) {
    final window = objects(page['items']);
    if (!_fresh(live, page, window)) return false;
    int anchors = 0;
    for (final row in window) {
      if (row['browsable'] != false ||
          row['playable'] is! bool ||
          CoverStore.slot('Songs', row).isEmpty) {
        return false;
      }
      final i = at[row['position']];
      if (i == null) continue;
      if (!_LibraryRun._matches(rows[i], row)) return false;
      anchors++;
    }
    final first = window.first['position'] as int;
    final last = window.last['position'] as int;
    final start = live._live.first['position'] as int;
    final end = live._live.last['position'] as int;
    if (first >= start ||
        last > end ||
        !at.containsKey(first) ||
        !at.containsKey(last) ||
        anchors < (window.length == 1 ? 1 : 2) ||
        rows.length + window.length - anchors > 10000) {
      return false;
    }
    // A backwards step may skip a clipped row, never an entire viewport.
    // A source position can also stand for an alphabet separator.
    if (last < start &&
        at.keys.where((p) => p > last && p < start).length > 1) {
      return false;
    }
    return true;
  }
}

// A local filter has its own order and row numbers. Bind its JPEGs only
// to the original numbered Songs slots, never to a playlist or a command.
class _SongRepair {
  _SongRepair(this.index, this.target, this.artist, this.partner, this.second);
  final int index;
  final _SongStamp target;
  final String artist;
  final _SongStamp? partner;
  final bool second;

  static Map<String, List<_SongRepair>> plan(
    List<Json> rows,
    Map<int, int> positions,
    Set<int> gaps,
    Set<int> conflicts,
  ) {
    final stamps = _SongCoverSearch.snapshot(rows);
    (String, String) credit(int i) =>
        (textValue(rows[i]['title']), textValue(rows[i]['subtitle']));
    final groups = <(String, String), List<int>>{};
    for (int i = 0; i < rows.length; i++) {
      (groups[credit(i)] ??= []).add(i);
    }
    bool uniqueNeighbour(int position) {
      final i = positions[position];
      return i != null &&
          stamps[i].position == position &&
          stamps[i].identity.isNotEmpty &&
          groups[credit(i)]!.length == 1;
    }

    final plan = <String, List<_SongRepair>>{};
    for (final i in gaps) {
      final stamp = stamps[i];
      final (title, artist) = credit(i);
      if (stamp.identity.isEmpty ||
          stamp.slot.isEmpty ||
          rows[i].containsKey('thumbKey') ||
          positions[stamp.position] != i ||
          !Remote.validSongQuery(title) ||
          artist.length >= 64) {
        continue;
      }
      final group = groups[(title, artist)]!;
      _SongStamp? partner;
      if (group.length != 1) {
        if (group.length != 2) continue;
        final j = group.first == i ? group.last : group.first;
        final peer = stamps[j];
        final start = min(stamp.position, peer.position);
        // The same title can cover different editions. Require one
        // original verified key plus a unique neighbour on each side.
        if (gaps.contains(j) ||
            conflicts.contains(j) ||
            peer.identity != stamp.identity ||
            peer.key.isEmpty ||
            peer.slot.isEmpty ||
            (peer.position - stamp.position).abs() != 1 ||
            positions[peer.position] != j ||
            !uniqueNeighbour(start - 1) ||
            !uniqueNeighbour(start + 2)) {
          continue;
        }
        partner = peer;
      }
      (plan[title] ??= []).add(
        _SongRepair(
          i,
          stamp,
          artist,
          partner,
          partner != null && stamp.position > partner.position,
        ),
      );
    }
    return plan;
  }

  bool fill(CoverStore covers, String player, String title, List<Json> result) {
    final exact = result
        .where((row) => row['title'] == title && row['subtitle'] == artist)
        .toList();
    final peer = partner;
    if (exact.length != (peer == null ? 1 : 2) ||
        exact.any(
          (row) => _SongCoverSearch._identity(row) != target.identity,
        )) {
      return false;
    }
    final key = textValue(exact[second ? 1 : 0]['thumbKey']);
    if (covers.lookup(player, key) == null ||
        covers.lookup(player, '', slot: target.slot) != null) {
      return false;
    }
    if (peer != null) {
      final a = exact.first['position'];
      final b = exact.last['position'];
      final known = covers.lookup(player, peer.key);
      if (result.length != 2 ||
          (a != null || b != null) &&
              (a is! int || a < 0 || b is! int || b != a + 1) ||
          known == null ||
          key == peer.key ||
          exact[second ? 0 : 1]['thumbKey'] != peer.key ||
          !listEquals(covers.lookup(player, '', slot: peer.slot), known)) {
        return false;
      }
    }
    covers.acceptPreview(player, key, '', slot: target.slot);
    return covers.lookup(player, '', slot: target.slot) != null;
  }
}

// In long playlists Apple Music sometimes drops every position after the
// first page. A verified forward chain can still identify a returning
// window. This is a display-only proof for one visit to one playlist.
class _ArtworkPlaylist extends _ArtworkReturn {
  _ArtworkPlaylist(super.source, this.keys, this.slots) : start = source._start;

  final List<String> keys;
  final List<String> slots;
  int start;

  static _ArtworkPlaylist? begin(Remote r, _LibraryRun list) {
    final prefix = list.playlistPreviews;
    if (prefix == null ||
        prefix.parent != r._displayParent ||
        prefix._chain.length != list.rows.length ||
        prefix._page != list.page ||
        list.end != list.rows.length ||
        list._start == 0 ||
        !list.canReturn ||
        !list.fromBeginning ||
        list._live.any((row) => row['position'] != null) ||
        r._collectionCover?['collectionId'] != list.frame['collectionId']) {
      return null;
    }
    final keys = list.rows.map(_SongCoverSearch._identity).toList();
    final slots = list.rows.map((row) => r._previewSlot(row)).toList();
    if (keys.contains('') ||
        keys.toSet().length != keys.length ||
        slots.contains('') ||
        slots.toSet().length != slots.length) {
      return null;
    }
    return _ArtworkPlaylist(list, keys, slots);
  }

  bool check(_LibraryRun live, Json page) {
    final window = objects(page['items']);
    if (!_fresh(live, page, window) ||
        window.length < 2 ||
        window.any((row) => row['position'] != null)) {
      return false;
    }
    final first = keys.indexOf(_SongCoverSearch._identity(window.first));
    final end = first + window.length;
    if (first < 0 ||
        first >= start ||
        end <= start ||
        end > start + live._live.length) {
      return false;
    }
    for (final (i, row) in window.indexed) {
      if (_SongCoverSearch._identity(row) != keys[first + i]) return false;
    }
    start = first;
    return true;
  }
}

class _ArtworkSync with _CoverReads {
  _ArtworkSync(this.player, this.scope);
  final String player;
  final String scope;
  final _age = Stopwatch()..start();
  @override
  int get pageLimit => 10000;
  static const _maxDuration = Duration(hours: 8);
  // Native still times out a silent page at 20 s. The exact matching
  // in-flight result can take up to 45 s, plus bridge delivery time.
  static const bridgeLimit = Duration(seconds: 47);
  ArtworkStage stage = ArtworkStage.playlists;
  int checked = 0, missing = 0, skipped = 0, index = 0;
  String order = '';
  String activity = 'Opening Playlists…';
  static const latePage =
      'This page took too long. Saved pictures are safe. Resume to recheck the list.';
  String pauseReason = '';
  bool prepared = false;
  bool progressTemporary = false;
  int _count = 0;
  final _gaps = <int>{};
  final recent = <Uint8List>[];
  // This hint can only be joined to the identical, still-live list. It is
  // never reconstituted from disk or used as a source of control IDs.
  Object? _location;
  _ArtworkSongs? _returnSongs;
  List<_ArtFolder>? _folders;
  int _pages = 0;
  bool _starting = true;

  ArtworkBookmark get mark => ArtworkBookmark(
    stage: stage,
    checked: checked,
    missing: missing,
    skipped: skipped,
    index: index,
    order: order,
    pendingRows: _count,
    pendingMissing: _gaps.length,
  );

  @override
  bool active(Remote r) =>
      identical(r._artworkSync, this) &&
      r._artworkAllowed &&
      r.scope == scope &&
      r._coverScope == player &&
      (_starting || !r.libraryInvalidated) &&
      _age.elapsed < _maxDuration;

  void resume(Remote r, ArtworkBookmark mark, _ArtworkSync? prior) {
    stage = mark.stage;
    checked = mark.checked;
    missing = mark.missing;
    skipped = mark.skipped;
    index = mark.index;
    order = mark.order;
    if (prior != null &&
        prior.player == player &&
        prior.scope == scope &&
        prior.stage == stage &&
        prior.index == index &&
        prior._location != null &&
        identical(prior._location, r.listLocation) &&
        !r.libraryInvalidated &&
        !r.libraryLoading &&
        r._run?.filtering == false &&
        r._run?.checkOnly == false &&
        (r._run?.fromBeginning == true || prior._returnSongs != null) &&
        (prior._returnSongs == null ||
            prior._returnSongs?.revision == r.library['revision']) &&
        r._run?.sameFrame(r.library) == true) {
      _location = prior._location;
      _folders = prior._folders;
      _returnSongs = prior._returnSongs;
      if (_returnSongs != null) {
        _count = prior._count;
        _gaps.addAll(prior._gaps);
      }
    }
  }

  bool _update(Remote r, String message) {
    if (!active(r)) return false;
    activity = message;
    r._notifyCoverResult();
    return active(r);
  }

  Future<bool> _save(Remote r) async {
    if (!active(r)) return false;
    final saved = await r.covers.markArtwork(player, mark);
    if (!active(r)) return false;
    if (progressTemporary != !saved) {
      progressTemporary = !saved;
      r._notifyCoverResult();
    }
    return active(r);
  }

  void _completeList() {
    checked += _count;
    missing += _gaps.length;
    _count = 0;
    _gaps.clear();
    _location = null;
    _returnSongs = null;
  }

  bool _page(Remote r, _LibraryRun list, String section) {
    if (!active(r) ||
        !identical(list, r._run) ||
        !list.assisted ||
        !list.fromBeginning ||
        list.filtering ||
        list.checkOnly ||
        list.expired ||
        list.scope != scope ||
        r.library['scopeSource'] != Remote.appleMusic ||
        r.library['scopeEpoch'] != r.state['sourceEpoch'] ||
        r.library['appleSongQuery'] != null ||
        r.appleSection != section) {
      return false;
    }
    if (section.isEmpty) {
      return r._matchesCollection &&
          r.library['albumTracks'] != true &&
          r._collectionCover?['section'] == 'Playlists' &&
          r._displayParent == _folders![index].slot;
    }
    return r.library['title'] == section &&
        list.parent.isEmpty &&
        r.appleLayout ==
            (section == 'Songs' ? 'tracks' : section.toLowerCase());
  }

  void Function()? _stopWaiting;
  void cancelImages() => _stopWaiting?.call();

  // Some bridge versions deliver the row references before their bytes.
  // Wait only on an outstanding hash for this exact page. A missing picture
  // cannot stall the traversal, and Stop releases the wait immediately.
  Future<void> _images(Remote r, {bool header = false}) async {
    final location = r.listLocation;
    final revision = r.library['revision'];
    bool waiting() {
      final pending = r._pendingAppleImages;
      return active(r) &&
          pending != null &&
          identical(pending.location, location) &&
          r.library['revision'] == revision &&
          (pending.missing.isNotEmpty || header && pending.awaitingHeader);
    }

    if (!waiting()) return;
    final ready = Completer<void>();
    void done() {
      if (!ready.isCompleted) ready.complete();
    }

    void check() {
      if (!waiting()) done();
    }

    _stopWaiting = done;
    r.addListener(check);
    final deadline = Timer(const Duration(seconds: 2), done);
    try {
      await ready.future;
    } finally {
      deadline.cancel();
      r.removeListener(check);
      _stopWaiting = null;
    }
  }

  // Keep one count per display position even if two pages overlap or the
  // player repeats its terminal suffix. Never count a JPEG reference alone.
  void _countRows(Remote r, _LibraryRun list, {bool all = false}) {
    _count = list.rows.length;
    final start = all ? 0 : list._start;
    final end = all ? _count : list.end;
    for (int i = start; i < end; i++) {
      _note(
        i,
        r.thumbnail(list.rows[i]),
        visible: i >= list._start && i < list.end,
      );
    }
  }

  void _note(int i, Uint8List? picture, {bool visible = true}) {
    if (picture == null) {
      _gaps.add(i);
    } else {
      _gaps.remove(i);
      // Only show real pictures from the current pass. Keep at most
      // three byte references, never row titles or playback controls.
      if (visible && !recent.contains(picture)) {
        recent.add(picture);
        if (recent.length > 3) recent.removeAt(0);
      }
    }
  }

  Future<bool> _scan(Remote r, String section, String label) async {
    final list = r._run;
    if (list == null || !_page(r, list, section)) return false;
    _starting = false;
    _location = list.location;
    bool first = true;
    while (_page(r, list, section)) {
      await _images(r);
      if (!_page(r, list, section)) return false;
      _countRows(r, list, all: first);
      first = false;
      final forward = list.hasMore;
      if (!forward && section == 'Songs') return true;
      if (!forward &&
          section.isEmpty &&
          !list.canReadEarlierCovers &&
          r._earlierContext &&
          _gaps.any((i) => i < list._start)) {
        final playlist = _ArtworkPlaylist.begin(r, list);
        if (playlist == null) return true;
        return _readEarlierTracks(r, playlist, label);
      }
      if (!forward &&
          (_gaps.isEmpty ||
              !r._earlierContext ||
              !list.canReadEarlierCovers ||
              !_gaps.any((i) => i < list._start))) {
        return true;
      }
      if (!_update(
        r,
        forward
            ? '$label · page ${list.page + 2}'
            : '$label · looking back at page ${list.page}',
      )) {
        return false;
      }
      if (++_pages % 5 == 0 && !await _save(r)) return false;
      final old = list._start;
      final count = _count;
      if (!_page(r, list, section) ||
          !await r._moveList(
            list,
            forward: forward,
            earlierCovers: !forward,
            stillRequested: () => _page(r, list, section),
          )) {
        return false;
      }
      if (forward
          ? list.rows.length <= count && list.hasMore
          : list._start >= old) {
        return false;
      }
    }
    return false;
  }

  Future<bool> _section(Remote r, String section) async {
    if (r._run == null ||
        _location != r.listLocation ||
        !_page(r, r._run!, section)) {
      if (!_update(r, 'Opening $section…')) return false;
      r._collectionCover = null;
      if (!await _read(r, {'section': section})) return false;
    }
    return _scan(r, section, section);
  }

  // No guessing titles, deriving a cover from the first song, or opening
  // an unnumbered row. Header and track passes share the exact same proof.
  bool _inventory(Remote r) {
    final rows = r.libraryRows;
    final names = <String, int>{};
    for (final row in rows) {
      final name = textValue(row['title']);
      names[name] = (names[name] ?? 0) + 1;
    }
    final folders = <_ArtFolder>[];
    for (final row in rows) {
      final name = textValue(row['title']);
      final slot = CoverStore.slot('Playlists', row);
      final safe =
          slot.isNotEmpty &&
          name.trim().isNotEmpty &&
          name.length < 128 &&
          names[name] == 1 &&
          row['browsable'] == true &&
          row['playable'] == false;
      folders.add((
        title: name,
        slot: safe ? slot : '',
        missing: r.thumbnail(row) == null,
      ));
    }
    final digest = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              for (final row in rows)
                [row['position'], row['rowKey'], row['title'], row['subtitle']],
            ]),
          ),
        )
        .toString();
    if (order.isNotEmpty && digest != order) {
      pauseReason =
          'The playlists changed. Choose Start over to check the new list.';
      return false;
    }
    order = digest;
    _folders = folders;
    return index <= folders.length;
  }

  Future<bool> _playlists(Remote r, {required bool headers}) async {
    if (_folders == null) {
      // Cold Resume. This is a verification pass, not another set of rows.
      if (!await _section(r, 'Playlists') || !_inventory(r)) return false;
      if (headers) {
        checked = 0;
        missing = 0;
        _completeList();
      } else {
        _count = 0;
        _gaps.clear();
        _location = null;
      }
    }
    final folders = _folders!;
    final targets = headers
        ? folders.where((f) => f.slot.isNotEmpty && f.missing).length
        : folders.length;
    var number = headers
        ? folders
              .take(index)
              .where((f) => f.slot.isNotEmpty && f.missing)
              .length
        : index;
    while (index < folders.length) {
      final folder = folders[index];
      if (folder.slot.isEmpty || (headers && !folder.missing)) {
        if (!headers && folder.slot.isEmpty) skipped++;
        index++;
        continue;
      }
      final label = headers ? 'Playlist covers' : 'Playlist';
      final message = '$label ${++number} of $targets';
      if (!_update(r, message)) return false;
      final list = r._run;
      if (headers ||
          list == null ||
          _location != list.location ||
          !_page(r, list, '')) {
        r._collectionCover = null;
        if (!await _open(r, folder.slot, folder.title)) return false;
      }
      _starting = false;
      await _images(r, header: true);
      if (!active(r) ||
          !r._matchesCollection ||
          r._displayParent != folder.slot) {
        return false;
      }
      if (headers) {
        if (missing > 0 && r._rowCover(folder.slot, '') != null) missing--;
      } else {
        if (!await _scan(r, '', message)) return false;
        _completeList();
      }
      index++;
      if (!await _save(r)) return false;
    }
    return true;
  }

  Future<bool> _readEarlierTracks(
    Remote r,
    _ArtworkPlaylist playlist,
    String label,
  ) async {
    // Resume a stopped unnumbered pass by verifying the prefix again.
    _location = null;
    bool current() =>
        active(r) &&
        r._earlierContext &&
        r.appleSection.isEmpty &&
        r._displayParent == _folders![index].slot &&
        r._run!.sameFrame(r.library);
    while (current()) {
      final live = r._run!;
      if (live.page == 0 ||
          !live.canReturn ||
          !_gaps.any((i) => i < playlist.start)) {
        return true;
      }
      final parent = live.frame['previousId'];
      if (!_LibraryRun._controlId(parent) ||
          !_update(r, '$label · looking back at page ${live.page}')) {
        return false;
      }
      if (++_pages % 5 == 0 && !await _save(r)) return false;
      if (!current() ||
          r.libraryLoading ||
          !await r._readPage(
            _PageRead(
              live,
              false,
              artworkWindow: (page) => current() && playlist.check(live, page),
            ),
            {'parent': parent, 'page': live.page - 1},
            stillRequested: current,
          )) {
        return false;
      }
      await _images(r);
      if (!current()) return false;
      for (final (offset, row) in r._run!._live.indexed) {
        final i = playlist.start + offset;
        if (!_gaps.contains(i)) continue;
        final key = textValue(row['thumbKey']);
        final slot = playlist.slots[i];
        if (key.isEmpty ||
            r.covers.lookup(player, key) == null ||
            r.covers.lookup(player, '', slot: slot) != null) {
          continue;
        }
        r.covers.acceptPreview(player, key, '', slot: slot);
        _note(i, r.covers.lookup(player, '', slot: slot));
      }
    }
    return false;
  }

  Future<bool> _readEarlierSongs(Remote r, _ArtworkSongs songs) async {
    _starting = false;
    while (active(r)) {
      final live = r._run;
      if (live == null || live._live.isEmpty) return false;
      bool current() =>
          identical(live, r._run) &&
          live.scope == scope &&
          !live.filtering &&
          !live.checkOnly &&
          identical(live.location, _location) &&
          live.sameFrame(r.library) &&
          r._coverContext &&
          r.appleSection == 'Songs' &&
          r.appleLayout == 'tracks' &&
          r.library['scopeEpoch'] == r.state['sourceEpoch'] &&
          r.library['scopeSource'] == Remote.appleMusic &&
          r.library['appleSongQuery'] == null;
      bool ready() => active(r) && current();
      // Stop never requests another page. A reply already on its way can
      // finish only in the same foreground session, so an explicit Resume
      // can use that exact viewport instead of re-reading the whole list.
      bool finishing() =>
          identical(r._pausedSync, this) &&
          r._artworkAllowed &&
          r.scope == scope &&
          r._coverScope == player;
      if (!ready()) return false;
      await _images(r);
      if (!ready()) return false;
      for (final row in live._live) {
        final position = row['position'] as int;
        final i = songs.at.putIfAbsent(position, () => songs.rows.length);
        if (i == songs.rows.length) songs.rows.add(_ArtworkSongs._entry(row));
        if (row.containsKey('thumbKey')) {
          final prior = songs.rows[i]['thumbKey'];
          if (prior != null && prior != row['thumbKey']) {
            songs.changedPictures.add(i);
          }
          songs.rows[i]['thumbKey'] = row['thumbKey'];
        }
        _note(i, r.thumbnail(row));
      }
      _count = songs.rows.length;
      final start = live._live.first['position'] as int;
      if (live.page == 0 ||
          !live.canReturn ||
          !_gaps.any((i) => (songs.rows[i]['position'] as int) < start)) {
        return true;
      }
      final parent = live.frame['previousId'];
      if (!_LibraryRun._controlId(parent) ||
          !_update(r, 'Songs · looking back at page ${live.page}')) {
        return false;
      }
      if (++_pages % 5 == 0 && !await _save(r)) return false;
      if (!ready() ||
          r.libraryLoading ||
          !await r._readPage(
            _PageRead(
              live,
              false,
              artworkWindow: (next) =>
                  (active(r) || finishing()) &&
                  current() &&
                  songs.check(live, next),
            ),
            {'parent': parent, 'page': live.page - 1},
            stillRequested: ready,
          )) {
        return false;
      }
      _location = r.listLocation;
    }
    return false;
  }

  // Match a missing numbered song only against a complete offline result
  // from Downloaded > Songs. Never copy a filtered position, an inferred
  // identity, an ambiguous release or a personal image into All songs.
  Future<bool> _songs(Remote r) async {
    if (_returnSongs == null) {
      if (!await _section(r, 'Songs')) return false;
      final list = r._run!;
      if (_gaps.isEmpty || !list.openedAllSongs) return true;
      if (r._earlierContext &&
          list.canReadEarlierCovers &&
          _gaps.any((i) => i < list._start)) {
        _returnSongs = _ArtworkSongs(list);
      }
    }
    final earlier = _returnSongs;
    if (earlier != null && !await _readEarlierSongs(r, earlier)) return false;
    if (_gaps.isEmpty || !r.hasSongSearch) return true;
    final rows = earlier?.rows ?? r._run!.rows;
    final positions = earlier?.at ?? r._run!._positions;
    final candidates = _SongRepair.plan(
      rows,
      positions,
      _gaps,
      earlier?.changedPictures ?? const {},
    );
    if (candidates.isEmpty) return true;
    _location = null;
    int step = 0;
    for (final entry in candidates.entries) {
      final title = entry.key;
      if (!_update(r, 'Checking songs ${++step} of ${candidates.length}') ||
          !r.hasSongSearch ||
          !await _read(r, {
            'parent': _LibraryRun.searchSongs,
            'songQuery': title,
          }) ||
          !r.hasSongSearch ||
          r.songQuery != title) {
        return false;
      }
      final result = r._run!;
      if (!result.hasMore &&
          !result.canReturn &&
          result.rows.every(
            (row) => _SongCoverSearch._identity(row).isNotEmpty,
          )) {
        await _images(r);
        if (!active(r) ||
            !identical(result, r._run) ||
            !r.hasSongSearch ||
            r.songQuery != title) {
          return false;
        }
        for (final repair in entry.value) {
          if (repair.fill(r.covers, player, title, result.rows)) {
            _gaps.remove(repair.index);
          }
        }
      }
      if (step % 5 == 0 && !await _save(r)) return false;
    }
    // Never send a cleanup click after Stop. On ordinary completion clear
    // only our own verified filter while that same field is still offered.
    return active(r) &&
        r.hasSongSearch &&
        await _read(r, {'parent': _LibraryRun.searchSongs, 'songQuery': ''}) &&
        r.hasSongSearch &&
        r.songQuery.isEmpty;
  }

  Future<bool> run(Remote r) async {
    if (!await _save(r)) return false;
    while (active(r)) {
      final ok = switch (stage) {
        ArtworkStage.playlists =>
          await _section(r, 'Playlists') && _inventory(r),
        ArtworkStage.headers => await _playlists(r, headers: true),
        ArtworkStage.songs => await _songs(r),
        ArtworkStage.tracks => await _playlists(r, headers: false),
        ArtworkStage.albums => await _section(r, 'Albums'),
        ArtworkStage.artists => await _section(r, 'Artists'),
      };
      if (!ok || !active(r)) {
        if (active(r) && pauseReason.isEmpty) {
          pauseReason = 'Couldn’t verify the next page. Resume to retry.';
        }
        return false;
      }
      _completeList();
      if (stage == ArtworkStage.artists) return true;
      stage = ArtworkStage.values[stage.index + 1];
      index = 0;
      if (!await _save(r)) return false;
    }
    return false;
  }
}
