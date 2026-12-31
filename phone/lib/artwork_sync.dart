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
  bool get syncingPlaylistArtwork => _artworkSync?.singlePlaylist == true;
  bool get offersArtworkSync => _artworkAllowed && !findingCovers;
  bool get canSyncArtwork =>
      offersArtworkSync && !busy && !savingSection && !libraryLoading;

  // A display-only preview, restored detail or album is never a folder
  // target. Keep the button in place while the next page is arriving.
  bool get showsPlaylistArtwork {
    final parent = _collectionCover;
    final title = textValue(parent?['title']);
    final slot = textValue(parent?['slot']);
    return _matchesCollection &&
        parent?['section'] == 'Playlists' &&
        parent?['playlistPage'] is int &&
        title.trim().isNotEmpty &&
        title.length < 128 &&
        slot == _displayParent &&
        RegExp(r'^[0-9a-f]{64}$').hasMatch(slot) &&
        library['albumTracks'] != true &&
        _previews &&
        canWake;
  }

  Object? get playlistArtworkGesture {
    final run = _run;
    if (!showsPlaylistArtwork ||
        !canSyncArtwork ||
        !_earlierContext ||
        run == null ||
        !run.fromBeginning ||
        run.expired ||
        run.filtering ||
        run.checkOnly ||
        !run.sameFrame(library) ||
        library['appleSongQuery'] != null ||
        textValue(library['collectionId']).isEmpty) {
      return null;
    }
    return (
      artworkGesture,
      run.gesture,
      run.location,
      _displayParent,
      _collectionCover!['title'],
      library['collectionId'],
    );
  }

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
      (_artworkResult?.player == _coverScope ? _artworkResult?.mark : null) ??
      covers.lastArtworkResult(_coverScope);
  bool get artworkPaused => !syncingArtwork && artworkBookmark != null;
  int? get pausedArtworkPlaylist {
    final saved = artworkBookmark;
    if (!artworkPaused ||
        saved == null ||
        _pausedSync?.orderChanged == true ||
        saved.stage != ArtworkStage.tracks ||
        saved.order.isEmpty ||
        saved.index >= 10000 ||
        saved.skipped >= 10000) {
      return null;
    }
    return saved.index + 1;
  }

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
    if (job.singlePlaylist || !job.prepared) return;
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

  /// Recheck only this playlist. Never consume, replace or clear the
  /// separate full-library receipt, even on Stop, a timeout or disconnect.
  Future<({int rows, int gaps, bool temporary, bool complete})?>
  syncPlaylistArtwork(Object gesture) async {
    if (playlistArtworkGesture != gesture) return null;
    final folder = (
      title: textValue(_collectionCover!['title']),
      slot: _displayParent,
      missing: false,
    );
    final job = _ArtworkSync(_coverScope, scope, singlePlaylist: true)
      ..stage = ArtworkStage.tracks
      .._folders = [folder]
      .._playlistHandles = {_run!.parent}
      ..activity = 'Opening this playlist…';
    _artworkSync = job;
    _libraryIntent = false;
    _forgetAppleStart();
    _keepSyncVisible(true);
    _notifyCoverResult();
    try {
      await covers.start();
      if (!job.active(this)) return null;
      final done = await job._playlists(this, headers: false);
      if (!job.active(this)) return null;
      if (!done) {
        return (
          rows: job._count,
          gaps: job._gaps.length,
          temporary: covers.hasTemporary,
          complete: false,
        );
      }
      // A reverse pass keeps only its current viewport. Return to the
      // actual playlist with new controls, never the old row handles.
      if (!fromBeginning) {
        if (!job._update(this, 'Returning to this playlist…') ||
            !await job._open(this, folder.slot, folder.title)) {
          return null;
        }
        await job._images(this, header: true);
      }
      await covers.settled;
      if (!job.active(this) ||
          !_matchesCollection ||
          _displayParent != folder.slot) {
        return null;
      }
      return (
        rows: job.checked,
        gaps: job.missing,
        temporary: covers.hasTemporary,
        complete: true,
      );
    } finally {
      if (identical(_artworkSync, job)) stopArtworkSync();
    }
  }

  Future<bool> syncArtwork(
    Object gesture, {
    bool restart = false,
    bool retryPlaylists = false,
    int? skipPlaylist,
  }) async {
    if (!canSyncArtwork ||
        gesture != artworkGesture ||
        skipPlaylist != null &&
            (restart ||
                retryPlaylists ||
                skipPlaylist != pausedArtworkPlaylist)) {
      return false;
    }
    final confirmed = artworkBookmark;
    final player = _coverScope;
    final job = _artworkSync = _ArtworkSync(
      player,
      scope,
      retryPlaylists: retryPlaylists,
    );
    _libraryIntent = false;
    _artworkResult = null;
    _forgetAppleStart();
    _keepSyncVisible(true);
    _notifyCoverResult();
    try {
      await covers.start();
      if (!job.active(this)) return false;
      final mark = restart ? null : artworkBookmark;
      if (skipPlaylist != null &&
          (mark == null || !identical(mark, confirmed))) {
        return false;
      }
      final prior = _pausedSync;
      _pausedSync = null;
      if (mark != null) {
        job.resume(this, mark, prior, verifyOrder: skipPlaylist != null);
        job._skipPlaylist = skipPlaylist;
      }
      job.prepared = true;
      if (!await job.run(this) || !job.active(this)) return false;
      await covers.settled;
      if (!job.active(this)) return false;
      // Only a run with deferred lists needs a lasting report. This
      // receipt can never be used to resume, open a list or grant a retry.
      final result = job.receipt(finished: true);
      final ok = await covers.markArtwork(
        player,
        result.deferred.isEmpty ? null : result,
      );
      if (!job.active(this)) return false;
      _artworkResult = (
        player: player,
        mark: result,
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
        ...?source.playlistPreviews?.pictures._seen,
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

  String? fill(
    CoverStore covers,
    String player,
    String title,
    List<Json> result,
  ) {
    final exact = result
        .where((row) => row['title'] == title && row['subtitle'] == artist)
        .toList();
    final peer = partner;
    if (exact.length != (peer == null ? 1 : 2) ||
        exact.any(
          (row) => _SongCoverSearch._identity(row) != target.identity,
        )) {
      return null;
    }
    final key = textValue(exact[second ? 1 : 0]['thumbKey']);
    if (covers.lookup(player, key) == null ||
        covers.lookup(player, '', slot: target.slot) != null) {
      return null;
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
        return null;
      }
    }
    covers.acceptPreview(player, key, '', slot: target.slot);
    return covers.lookup(player, '', slot: target.slot) == null ? null : key;
  }
}

// Only the current confirmed pass may reuse its own Downloaded Songs
// inventory. Keep neither names nor handles. A hash is a display hint,
// never a playback ID. A later live image always takes precedence.
class _ScannedSongs {
  final _unique = <String, ArtworkSongProof?>{};
  String digest = '';

  static String _credit(Json row) {
    final title = textValue(row['title']);
    final artist = textValue(row['subtitle']);
    if (title.trim().isEmpty ||
        title.length >= 128 ||
        artist.trim().isEmpty ||
        artist.length >= 64) {
      return '';
    }
    return sha256.convert(utf8.encode(jsonEncode([title, artist]))).toString();
  }

  // AppleUiModel includes the cell resource and class in LibraryViewport.key.
  // The same full labels therefore have different keys in Songs and a
  // playlist. Require both exact layouts, never just their visible credits.
  // This is only a display hint for the two surfaces in this confirmed scan.
  static bool _knownLayout(Json row, {required bool playlist}) {
    final title = textValue(row['title']);
    final artist = textValue(row['subtitle']);
    if (title.contains('\u0000') || artist.contains('\u0000')) return false;
    final cell = playlist ? 'collection_list_item' : 'small_list_d_item';
    final type = playlist
        ? 'android.view.ViewGroup'
        : 'android.widget.FrameLayout';
    final full = [
      'com.apple.android.music:id/$cell',
      title,
      artist,
      type,
    ].join('\u0000');
    final input = StringBuffer();
    for (final part in [title, artist, 'false', 'true', full]) {
      input
        ..write(part.length)
        ..write(':')
        ..write(part);
    }
    return row['rowKey'] ==
        sha256
            .convert(utf8.encode(input.toString()))
            .toString()
            .substring(0, 32);
  }

  void collect(
    CoverStore covers,
    String player,
    List<Json> rows,
    Set<int> conflicts,
    Map<int, String> repaired,
  ) {
    for (final (i, row) in rows.indexed) {
      final credit = _credit(row);
      if (credit.isEmpty) continue;
      // A fresh scan can show a row from its verified saved link without
      // receiving a new thumbnail. Use that same link for playlist recovery
      // only after identifying the row in this pass's full Songs inventory.
      final key =
          repaired[i] ??
          covers.songPreviewKey(player, row) ??
          textValue(row['thumbKey']);
      final identity = _SongCoverSearch._identity(row);
      // Keep a duplicate disqualified even if only one edition had a JPEG.
      final verified =
          !_unique.containsKey(credit) &&
          identity.isNotEmpty &&
          !conflicts.contains(i) &&
          CoverStore.slot('Songs', row).isNotEmpty &&
          key.isNotEmpty &&
          covers.lookup(player, key) != null;
      _unique[credit] = verified
          ? (
              identity: identity,
              jpeg: key,
              slot: CoverStore.slot('Songs', row),
              songsLayout: _knownLayout(row, playlist: false),
            )
          : null;
    }
  }

  void fill(Remote r, String player, _LibraryRun list, Set<int> gaps) {
    if (_unique.isEmpty ||
        gaps.isEmpty ||
        !identical(r._run, list) ||
        list.hasMore ||
        !list.fromBeginning ||
        list.end != list.rows.length ||
        !r._earlierContext ||
        !r._matchesCollection) {
      return;
    }
    final credits = list.rows.map(_credit).toList();
    final many = <String>{};
    final seen = <String>{};
    for (final credit in credits) {
      if (!seen.add(credit)) many.add(credit);
    }
    for (final i in gaps.toList()) {
      final row = list.rows[i];
      final credit = credits[i];
      final hit = _unique[credit];
      final identity = _SongCoverSearch._identity(row);
      if (hit == null ||
          many.contains(credit) ||
          row.containsKey('thumbKey') ||
          row.containsKey('thumb') ||
          identity.isEmpty ||
          hit.identity != identity &&
              !(hit.songsLayout && _knownLayout(row, playlist: true)) ||
          r.covers.lookup(player, hit.jpeg) == null ||
          !identical(
            r.covers.lookup(player, hit.jpeg),
            r.covers.lookup(player, '', slot: hit.slot),
          )) {
        continue;
      }
      final saved = r._previewSlot(row, displayOnly: true);
      if (saved.isEmpty &&
          list.playlistPreviews?.pictures.needsReturn == true) {
        continue;
      }
      final slot = saved.isEmpty
          ? r._occurrenceSlot(row, complete: true)
          : saved;
      if (slot.isEmpty || r.covers.lookup(player, '', slot: slot) != null) {
        continue;
      }
      r.covers.acceptPreview(player, hit.jpeg, '', slot: slot);
      if (r.thumbnail(row) != null) gaps.remove(i);
    }
  }
}

// In long playlists Apple Music sometimes drops every position after the
// first page. A verified forward chain can still identify a returning
// window. This is a display-only proof for one visit to one playlist.
class _ArtworkPlaylist extends _ArtworkReturn {
  _ArtworkPlaylist(super.source, this.keys, this.slots)
    : _at = Map.of(source._at),
      _positions = Map.of(source._positions),
      _joins = {...?source.playlistPreviews?.pictures._joins},
      start = source._start;

  final Map<int, int> _at;
  final Map<int, int> _positions;
  final List<String> keys;
  final List<String> slots;
  final _context = <int, int>{};
  final _pairs = <int, (int, String)>{};
  final Set<({int first, int last})> _joins;
  final _pending = <int, String>{};
  final _observed = <int, String>{};
  final _forward = <int>{};
  bool _numberedOpening = false;
  Json? _opening;
  bool _freshReturn = false;
  late final bool doublePass = _joins.isNotEmpty;
  int start;

  static _ArtworkPlaylist? begin(Remote r, _LibraryRun list, Set<int> gaps) {
    final prefix = list.playlistPreviews;
    final byView = r._previewPages?.coversEntirePlaylist(list) == true;
    if (prefix == null ||
        prefix.parent != r._displayParent ||
        (!byView && prefix._chain.isEmpty) ||
        list.end != list.rows.length ||
        list._start == 0 ||
        !list.canReturn ||
        !list.fromBeginning ||
        list._live.any((row) => row['position'] != null) ||
        r._collectionCover?['collectionId'] != list.frame['collectionId']) {
      return null;
    }
    // A duplicate must not invalidate unrelated tracks. If the usual
    // single-row proof fails, require verified two-sided context, both
    // here and in the incoming window. Never borrow a different row's JPEG.
    final keys = list.rows.map(_identity).toList();
    if (keys.contains('')) return null;
    final counts = <String, int>{};
    for (final key in keys) {
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final used = <String>{};
    final slots = List.filled(keys.length, '');
    final result = _ArtworkPlaylist(list, keys, slots);
    // A complete, unambiguous forward walk can prove the boundary
    // between the opening and the next row even if the return clips it.
    // Keep the original frame only during this visit, never for actions.
    if (list.page >= 2 &&
        !list.displayTail &&
        prefix._chain.length == keys.length &&
        prefix.pictures._labels.length == keys.length &&
        prefix.pictures._page == list.page &&
        prefix.pictures._uncertain.isEmpty &&
        !result.doublePass &&
        counts.length == keys.length &&
        list._first['previousId'] == null &&
        list._first['viewRevision'] == null &&
        list._first['nextPage'] == 1) {
      result._opening = list._first;
    }
    for (final i in gaps) {
      final row = list.rows[i];
      if (row.containsKey('thumbKey') ||
          row.containsKey('thumb') ||
          _SongCoverSearch._identity(row).isEmpty) {
        continue;
      }
      var slot = counts[keys[i]] == 1 && (byView || i < prefix._chain.length)
          ? r._previewSlot(row, displayOnly: byView)
          : '';
      if (slot.isEmpty) {
        slot = r._occurrenceSlot(row, complete: true, shared: true);
        final first = slot.isEmpty ? null : prefix.pictures.pairAt(i);
        if (first != null) {
          final sibling = list.rows[i == first ? i + 1 : i - 1];
          if ((sibling.containsKey('thumbKey') ||
                  sibling.containsKey('thumb')) &&
              textValue(sibling['thumbKey']).isEmpty) {
            continue;
          }
          result._pairs[i] = (first, textValue(sibling['thumbKey']));
        }
        if (slot.isNotEmpty) {
          result._context[i] = prefix.pictures._returnOnly(i)
              ? 2
              : prefix.pictures.radius(i);
        }
      }
      if (slot.isNotEmpty && used.add(slot)) slots[i] = slot;
    }
    if (!gaps.any((i) => i < list._start && slots[i].isNotEmpty)) return null;
    if (result.doublePass) {
      // Forward photos beyond a provisional overlap have no durable
      // occurrence yet. Stage just their hashes alongside the repairs.
      // Commit neither until the same walk proves every join and returns
      // to the numbered opening. Never request more pages just for this.
      for (final (i, row) in list.rows.indexed) {
        final key = textValue(row['thumbKey']);
        if (gaps.contains(i) ||
            key.isEmpty ||
            row['position'] != null ||
            r.covers.lookup(r._coverScope, key) == null) {
          continue;
        }
        final slot = r._occurrenceSlot(row);
        if (slot.isEmpty || !used.add(slot)) continue;
        final prior = r.covers.lookup(r._coverScope, '', slot: slot);
        if (prior == null &&
            r._previewSlot(row, displayOnly: true).isNotEmpty) {
          continue;
        }
        slots[i] = slot;
        result._forward.add(i);
        result._pending[i] = key;
      }
    }
    return result;
  }

  // A disabled row can establish ordering, but cannot supply or receive
  // a picture. Include the Companion's full-label hash and action flags.
  static String _identity(Json row) {
    final key = textValue(row['rowKey']);
    if (row['playable'] is! bool ||
        row['browsable'] != false ||
        textValue(row['title']).trim().isEmpty ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(key)) {
      return '';
    }
    return jsonEncode([key, row['title'], row['subtitle'], row['playable']]);
  }

  // On the way back, Apple Music can restore numbers near the top of
  // the playlist. They may corroborate a unique match, never create one.
  // Do not infer any missing positions or copy them into the live list.
  bool _agrees(int offset, List<Json> window) {
    if (window.every((row) => row['position'] == null)) return true;
    final first = window.first['position'];
    if (first is! int || first < 0) return false;
    var anchors = 0;
    for (final (i, row) in window.indexed) {
      final position = row['position'];
      final index = offset + i;
      if (position is! int || position != first + i) return false;
      if (_at.containsKey(index) || _positions.containsKey(position)) {
        if (_at[index] != position || _positions[position] != index) {
          return false;
        }
        anchors++;
      }
    }
    return anchors >= 2;
  }

  // The last backward scroll may end immediately before the last
  // verified return window. Only accept the exact numbered opening,
  // after at least one ordinary overlapping return. Require two distinct
  // original JPEGs at their verified positions. Never bridge a gap.
  bool _adjacentOpening(Remote r, Json page, List<Json> window) {
    final opening = _opening;
    if (opening == null ||
        page['page'] != 0 ||
        page['previousId'] != null ||
        page['viewRevision'] != null ||
        page['appleSongSearch'] == true ||
        page['applePlaylistFirstRead'] == true ||
        page['applePlaylistReturn'] == true ||
        textValue(page['revision']).trim().isEmpty ||
        PlaylistAction.values.any((b) => page.containsKey(b.key)) ||
        window.length < 3 ||
        window.length != start ||
        !_LibraryRun._samePage(opening, page, window)) {
      return false;
    }
    final old = objects(opening['items']);
    final anchors = <String>{};
    for (final (i, row) in window.indexed) {
      if (_SongCoverSearch._identity(row).isEmpty ||
          row['position'] is! int ||
          _at[i] != row['position']) {
        return false;
      }
      final prior = textValue(old[i]['thumbKey']);
      if (prior.isEmpty || !row.containsKey('thumbKey')) continue;
      if (row['thumbKey'] != prior) return false;
      if (r.covers.lookup(r._coverScope, prior) != null) anchors.add(prior);
    }
    return anchors.length >= 2;
  }

  bool check(Remote r, _LibraryRun live, Json page) {
    final window = objects(page['items']);
    _freshReturn = false;
    if (!_fresh(live, page, window) || window.length < 2) return false;
    final incoming = window.map(_identity).toList();
    if (incoming.contains('')) return false;
    _freshReturn = true;
    int? match;
    // Require a unique full overlap. Never pick the first of two matching
    // windows, even when only one would move in the requested direction.
    for (var i = 0; i + incoming.length <= keys.length; ++i) {
      if (keys[i] != incoming.first ||
          !incoming.indexed.every((e) => e.$2 == keys[i + e.$1])) {
        continue;
      }
      if (match != null) return false;
      match = i;
    }
    if (match == null ||
        match >= start ||
        match + incoming.length > start + live._live.length ||
        !_agrees(match, window) ||
        match + incoming.length <= start &&
            (match != 0 || !_adjacentOpening(r, page, window))) {
      return false;
    }
    if (doublePass) {
      final first = match;
      _joins.removeWhere(
        (span) => first <= span.first && first + window.length > span.last,
      );
      _numberedOpening = first == 0 && window.first['position'] != null;
    }
    start = match;
    return true;
  }
}

class _ArtworkSync with _CoverReads {
  _ArtworkSync(
    this.player,
    this.scope, {
    this.singlePlaylist = false,
    this.retryPlaylists = false,
  });
  // This permission exists only inside a single foreground confirmation.
  final bool retryPlaylists;
  List<int> _deferred = const [];
  bool _retryPending = false;
  // Reject handles seen on the rejected page. Retain them only while
  // retrying this list, never as targets or part of the receipt.
  final _failedHandles = <Object?>{};
  String _openedParent = '';
  int? _retryIndex;
  final bool singlePlaylist;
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
  bool orderChanged = false;
  bool prepared = false;
  bool progressTemporary = false;
  int _count = 0;
  final _gaps = <int>{};
  final recent = <Uint8List>[];
  // This hint can only be joined to the identical, still-live list. It is
  // never reconstituted from disk or used as a source of control IDs.
  Object? _location;
  _ArtworkSongs? _returnSongs;
  _ScannedSongs _scannedSongs = _ScannedSongs();
  List<_ArtFolder>? _folders;
  // One explicit action, only for the confirmed ordinal and order. Never
  // restore this choice from disk or carry it into a later Resume.
  int? _skipPlaylist;
  int _pages = 0;
  bool _starting = true;

  // A cold resume verifies folder order before opening the next playlist.
  // Those headers already contributed to checked. Do not display or save
  // another 108 pending rows as if they were songs inside the playlist.
  bool get _checkingOrder =>
      _folders == null &&
      (stage == ArtworkStage.headers || stage == ArtworkStage.tracks);

  ArtworkBookmark get mark => receipt();
  ArtworkBookmark receipt({bool finished = false}) => ArtworkBookmark(
    finished: finished,
    deferred: _deferred,
    stage: stage,
    checked: checked,
    missing: missing,
    skipped: skipped,
    index: index,
    order: order,
    songsDigest: stage == ArtworkStage.tracks ? _scannedSongs.digest : '',
    pendingRows: _checkingOrder ? 0 : _count,
    pendingMissing: _checkingOrder ? 0 : _gaps.length,
  );

  @override
  bool active(Remote r) =>
      identical(r._artworkSync, this) &&
      r._artworkAllowed &&
      r.scope == scope &&
      r._coverScope == player &&
      (_starting || !r.libraryInvalidated) &&
      _age.elapsed < _maxDuration;

  void resume(
    Remote r,
    ArtworkBookmark mark,
    _ArtworkSync? prior, {
    required bool verifyOrder,
  }) {
    stage = mark.stage;
    checked = mark.checked;
    missing = mark.missing;
    skipped = mark.skipped;
    _deferred = mark.deferred;
    index = mark.index;
    order = mark.order;
    if (stage == ArtworkStage.tracks) _scannedSongs.digest = mark.songsDigest;
    if (prior == null ||
        prior.player != player ||
        prior.scope != scope ||
        prior.stage != stage ||
        prior.index != index ||
        prior.order != order) {
      return;
    }
    // This index holds only hashes from the already completed Songs
    // stage. Never retain it across a new player, epoch or Start over.
    if (stage == ArtworkStage.tracks &&
        order.isNotEmpty &&
        prior._scannedSongs.digest == mark.songsDigest) {
      _scannedSongs = prior._scannedSongs;
    }
    if (!verifyOrder &&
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
    if (singlePlaylist) return true;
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

  bool checkingPlaylist(Remote r, _LibraryRun list) =>
      stage == ArtworkStage.tracks &&
      _folders != null &&
      index < _folders!.length &&
      active(r) &&
      r._earlierContext &&
      identical(_location, list.location) &&
      _page(r, list, '');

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
    final playlist = checkingPlaylist(r, list);
    for (int i = start; i < end; i++) {
      final row = list.rows[i];
      final visible = i >= list._start && i < list.end;
      if (playlist && visible) {
        // A short terminal scroll can reveal JPEGs under fresh handles
        // without adding any rows. Reuse the proven opening slot so the
        // image survives a cold visit before reaching that last scroll.
        final live = list._live[i - list._start];
        final key = textValue(live['thumbKey']);
        if (row['id'] != live['id'] &&
            key.isNotEmpty &&
            row['thumbKey'] == key &&
            list.uniquePictureKey(textValue(row['rowKey'])) &&
            _LibraryRun._matches(row, live) &&
            _SongCoverSearch._identity(row).isNotEmpty &&
            r.covers.lookup(player, key) != null) {
          final slot = r._previewSlot(row, displayOnly: true);
          if (slot.isNotEmpty &&
              r.covers.lookup(player, '', slot: slot) == null) {
            r.covers.acceptPreview(player, key, '', slot: slot);
          }
        }
      }
      _note(i, r.thumbnail(row), visible: visible);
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
      final forward = list.hasMore;
      // At the end, earlier page edges finally have enough neighbours to
      // confirm or retire their saved previews. Count each position once.
      final complete =
          !forward && section.isEmpty && list.end == list.rows.length;
      _countRows(r, list, all: first || complete);
      first = false;
      if (!forward && section == 'Songs') return true;
      if (complete) {
        _scannedSongs.fill(r, player, list, _gaps);
      }
      if (!forward &&
          section.isEmpty &&
          !list.canReadEarlierCovers &&
          r._earlierContext &&
          _gaps.any((i) => i < list._start)) {
        final playlist = _ArtworkPlaylist.begin(r, list, _gaps);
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

  Future<bool> _section(
    Remote r,
    String section, {
    bool verifying = false,
  }) async {
    if (r._run == null ||
        _location != r.listLocation ||
        !_page(r, r._run!, section)) {
      if (!verifying && !_update(r, 'Opening $section…')) return false;
      r._collectionCover = null;
      if (!await _read(r, {'section': section})) return false;
    }
    return _scan(r, section, verifying ? 'Checking playlist order' : section);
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
      orderChanged = true;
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
      if (!headers &&
          _scannedSongs._unique.isEmpty &&
          _scannedSongs.digest.isNotEmpty) {
        final proofs = await r.covers.loadSongProofs(
          player,
          scope,
          order,
          _scannedSongs.digest,
        );
        if (!active(r)) return false;
        _scannedSongs._unique.addAll(proofs);
      }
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
    var folders = _folders!;
    if (_skipPlaylist case final target?) {
      // Cold revalidation above must have proved the entire folder order.
      // Exclude the incomplete list from totals. Keep any verified JPEGs.
      if (headers || target != index + 1 || index >= folders.length) {
        return false;
      }
      _skipPlaylist = null;
      skipped++;
      index++;
      if (!await _save(r)) return false;
    }
    final targets = headers
        ? folders.where((f) => f.slot.isNotEmpty && f.missing).length
        : folders.length;
    var headerNumber = headers
        ? folders
              .take(index)
              .where((f) => f.slot.isNotEmpty && f.missing)
              .length
        : 0;
    while (index < folders.length) {
      final folder = folders[index];
      if (folder.slot.isEmpty || (headers && !folder.missing)) {
        if (!headers && folder.slot.isEmpty) skipped++;
        index++;
        continue;
      }
      final attempt = _retryIndex == index ? ' · second attempt' : '';
      final message = singlePlaylist
          ? 'This playlist'
          : headers
          ? 'Playlist covers ${++headerNumber} of $targets'
          : 'Playlist ${index + 1} of $targets$attempt';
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
        _openedParent = r._run!.parent;
        if (!await _scan(r, '', message)) {
          if (!await _recheckOrder(r, folder)) return false;
          folders = _folders!;
          if (_retryIndex != index) {
            _retryIndex = index;
            if (!await _save(r)) return false;
            continue;
          }
          _deferred = List.unmodifiable([..._deferred, index + 1]);
          skipped++;
        } else {
          _completeList();
        }
        _retryIndex = null;
        _failedHandles.clear();
      }
      index++;
      if (!await _save(r)) return false;
    }
    return true;
  }

  Future<bool> _recheckOrder(Remote r, _ArtFolder folder) async {
    if (!_retryPending ||
        !active(r) ||
        r._run != null ||
        r.library.isNotEmpty) {
      return false;
    }
    _retryPending = false;
    // Re-read the complete overview on BOTH failures. Never skip by
    // stale index. While doing this, exclude all partial rows and
    // verification-only headers from both saved and visible totals.
    _folders = null;
    _location = null;
    _count = 0;
    _gaps.clear();
    r._collectionCover = null;
    if (!_update(r, 'Verifying the order for playlist ${index + 1}…') ||
        !await _section(r, 'Playlists', verifying: true) ||
        !_inventory(r)) {
      return false;
    }
    final folders = _folders!;
    _location = null;
    _count = 0;
    _gaps.clear();
    return index < folders.length &&
        folders[index].slot == folder.slot &&
        folders[index].title == folder.title &&
        active(r);
  }

  // Only an actual, fresh reply for the requested playlist can count
  // as a failed attempt. Timeouts, untrusted handles, changed source or
  // collection, backgrounding and Stop must still end this foreground job.
  void _failedWindow(
    Remote r,
    _LibraryRun live,
    Json page, {
    required bool forward,
  }) {
    if (!retryPlaylists ||
        singlePlaylist ||
        _retryPending ||
        stage != ArtworkStage.tracks ||
        _folders == null ||
        index >= _folders!.length ||
        index >= 10000 ||
        skipped >= 10000 ||
        !active(r) ||
        !r._earlierContext ||
        r.appleSection.isNotEmpty ||
        r._displayParent != _folders![index].slot ||
        !identical(live, r._run) ||
        !live.sameFrame(r.library) ||
        !live._sameCollection(page) ||
        page['albumTracks'] == true ||
        page['scopeSource'] != Remote.appleMusic ||
        page['scopeEpoch'] != r.state['sourceEpoch'] ||
        page['atEnd'] == true ||
        page['viewRevision'] != null ||
        page['appleSongQuery'] != null ||
        page['appleSongSearch'] == true ||
        page['applePlaylistFirstRead'] == true ||
        page['applePlaylistReturn'] == true ||
        page.containsKey('playlistCheckRevision') ||
        PlaylistAction.values.any((button) => page.containsKey(button.key)) ||
        page['revision'] == live.frame['revision'] ||
        page['revision'] == live._first['revision'] ||
        page['loading'] == true ||
        page['revision'] is! String ||
        textValue(page['revision']).trim().isEmpty ||
        _failedHandles.contains(page['revision']) ||
        page['page'] != (forward ? live.page + 1 : live.page - 1) ||
        page['requestedParent'] !=
            live.frame[forward ? 'parent' : 'previousId'] ||
        !_LibraryRun._controlId(page['requestedParent']) ||
        (forward &&
            (page['nextPage'] != null || page['parent'] != 'ui:current'))) {
      return;
    }
    final rows = objects(page['items']);
    if (rows.length < 2 ||
        rows.any((e) => _ArtworkPlaylist._identity(e).isEmpty)) {
      return;
    }
    final used = <Object?>{
      ..._failedHandles,
      ...?live.playlistPreviews?.pictures._seen,
      _openedParent,
      live.parent,
      live.frame['backId'],
      live.frame['parent'],
      live.frame['previousId'],
      for (final row in live.rows) row['id'],
      for (final row in live._live) row['id'],
    };
    if (!used.add(page['revision'])) return;
    final handles = [
      page['backId'],
      if (forward || page['previousId'] != null) page['previousId'],
      if (!forward) page['parent'],
      for (final row in rows) row['id'],
    ];
    for (final id in handles) {
      if (!_LibraryRun._controlId(id) || !used.add(id)) return;
    }
    if (!_LibraryRun._controlId(_openedParent) ||
        _failedHandles.contains(_openedParent)) {
      return;
    }
    _failedHandles.addAll([page['revision'], _openedParent, ...handles]);
    (_playlistHandles ??= {}).add(_openedParent);
    // Retire this list before requesting fresh controls. No rejected
    // rows can be displayed or passed to the cover cache.
    _retryPending = true;
    pauseReason = '';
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
    void save(int i, String key) {
      final slot = playlist.slots[i];
      final image = r.covers.lookup(player, key);
      if (image == null) return;
      final old = r.covers.lookup(player, '', slot: slot);
      if (old == null ||
          playlist._forward.contains(i) && !identical(old, image)) {
        r.covers.acceptPreview(player, key, '', slot: slot);
      }
      if (_gaps.contains(i) &&
          identical(r.covers.lookup(player, '', slot: slot), image)) {
        _note(i, image);
      }
    }

    while (current()) {
      final live = r._run!;
      if (playlist.doublePass && playlist.start == 0) {
        if (playlist._joins.isEmpty && playlist._numberedOpening) {
          playlist._pending.forEach(save);
        }
        return true;
      }
      if (live.page == 0 ||
          !live.canReturn ||
          !playlist.doublePass &&
              !_gaps.any(
                (i) => i < playlist.start && playlist.slots[i].isNotEmpty,
              )) {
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
              artworkWindow: (page) {
                if (!current()) return false;
                if (playlist.check(r, live, page)) return true;
                if (playlist._freshReturn) {
                  _failedWindow(r, live, page, forward: false);
                }
                return false;
              },
            ),
            {'parent': parent, 'page': live.page - 1},
            stillRequested: current,
          )) {
        return false;
      }
      await _images(r);
      if (!current()) return false;
      final window = r._run!._live;
      for (final (offset, row) in window.indexed) {
        final i = playlist.start + offset;
        if (playlist._forward.contains(i)) {
          // A conflict anywhere in the verified return retires the staged
          // match even if that particular window clips its neighbours.
          if (row.containsKey('thumbKey') &&
              row['thumbKey'] != playlist._pending[i]) {
            playlist._pending.remove(i);
          }
          continue;
        }
        if (!_gaps.contains(i)) continue;
        // A duplicate in a numbered opening has no occurrence slot.
        // The return can independently restore that exact numbered row
        // through the normal live-page cache. Count it only after both
        // its verified JPEG and its original display slot agree.
        final number = playlist._at[i];
        if (number != null && row['position'] == number) {
          final key = textValue(row['thumbKey']);
          final picture = r.covers.lookup(player, key);
          final slot = CoverStore.playlistTrackSlot(r._displayParent, row);
          if (picture != null &&
              identical(picture, r.covers.lookup(player, '', slot: slot))) {
            _note(i, picture);
            continue;
          }
        }
        final key = textValue(row['thumbKey']);
        final slot = playlist.slots[i];
        if (slot.isEmpty || key.isEmpty) continue;
        // A clipped window cannot prove the occurrence, but a different
        // JPEG there contradicts a match in either direction of overlap.
        if (playlist.doublePass &&
            playlist._observed.putIfAbsent(i, () => key) != key) {
          playlist._pending[i] = '';
          continue;
        }
        final required = playlist._context[i] ?? 0;
        if (offset < required || offset + required >= window.length) {
          continue;
        }
        final pair = playlist._pairs[i];
        if (pair != null) {
          final first = pair.$1 - playlist.start;
          if (first < 2 ||
              first + 3 >= window.length ||
              window[first]['thumbKey'] != key ||
              window[first + 1]['thumbKey'] != key ||
              pair.$2.isNotEmpty && pair.$2 != key) {
            continue;
          }
        }
        if (playlist.doublePass) {
          // Do not retain bytes or publish a partial match while the
          // return is unconfirmed. Conflicting images retire the entry.
          playlist._pending.update(
            i,
            (old) => old == key ? old : '',
            ifAbsent: () => key,
          );
        } else {
          save(i, key);
        }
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
      if (!list.openedAllSongs) return true;
      if (r._earlierContext &&
          list.canReadEarlierCovers &&
          _gaps.any((i) => i < list._start)) {
        _returnSongs = _ArtworkSongs(list);
      }
    }
    final earlier = _returnSongs;
    if (earlier != null && !await _readEarlierSongs(r, earlier)) return false;
    final rows = earlier?.rows ?? r._run!.rows;
    final conflicts = earlier?.changedPictures ?? const <int>{};
    final repaired = <int, String>{};
    if (_gaps.isNotEmpty && r.hasSongSearch) {
      final positions = earlier?.at ?? r._run!._positions;
      final candidates = _SongRepair.plan(rows, positions, _gaps, conflicts);
      if (!await _repairSongs(r, candidates, repaired)) return false;
    }
    // Count duplicates against the full, unfiltered list. A fresh JPEG
    // verified during repair can fill a missing key for that same row.
    // Never carry a filter's positions or actions into the playlist.
    _scannedSongs.collect(r.covers, player, rows, conflicts, repaired);
    _scannedSongs.digest = await r.covers.saveSongProofs(
      player,
      scope,
      order,
      _scannedSongs._unique,
    );
    return active(r);
  }

  Future<bool> _repairSongs(
    Remote r,
    Map<String, List<_SongRepair>> candidates,
    Map<int, String> repaired,
  ) async {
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
          final key = repair.fill(r.covers, player, title, result.rows);
          if (key != null) {
            repaired[repair.index] = key;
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
