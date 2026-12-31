part of 'remote.dart';

// Apple Music 7.1 can omit every RecyclerView position on Back or when
// clearing a Downloads search. Retain display slots for complete, verified
// viewports across restarts. Never infer positions for alignment or taps.
class _PreviewPages {
  // Both display chains must cover the same prefix on Sync and ordinary
  // visits. The small, manually requested repair has its own lower limits.
  static const prefixLimit = 2048;
  Object? _location;
  CoverStore? _store;
  final _restored = <String, ({String view, int index, int size, int row})>{};
  final _seen = <String>{};
  final _starts = <String, int>{};
  String _prefix = '';
  int _end = 0;
  int _page = -1;

  void capture(
    Remote r,
    List<Json> rows, {
    String? playlist,
    bool remember = true,
  }) {
    final run = r._run;
    final section = r.appleSection;
    final songs = section == 'Songs' || playlist != null;
    if (run == null ||
        run.expired ||
        r.songQuery.isNotEmpty ||
        r.library['scopeSource'] != Remote.appleMusic ||
        r.library['scopeEpoch'] != r.state['sourceEpoch'] ||
        textValue(r.state['sourceEpoch']).isEmpty ||
        rows.length < 2 ||
        rows.length != run._live.length) {
      return;
    }
    if (playlist != null) {
      if (!run.fromBeginning ||
          (run.page == 0 && run.canReturn) ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(playlist)) {
        return;
      }
    } else if (r.library['title'] != section) {
      return;
    } else if (songs) {
      // Apple's search field can disappear while scrolling. The explicit
      // top-level Songs list still proves a display-only view. A search
      // response or an unverified parent cannot acquire that identity.
      if (r.appleLayout != 'tracks' ||
          r.library['appleSongQuery'] != null ||
          (run.page == 0 && run.canReturn) ||
          (!r.hasSongSearch &&
              (!run.assisted ||
                  !run.fromBeginning ||
                  !run.openedAllSongs ||
                  run.scope != r.scope ||
                  !r.assistedReady ||
                  r.libraryInvalidated))) {
        return;
      }
    } else if (!const {'Playlists', 'Albums', 'Artists'}.contains(section) ||
        r.appleLayout != section.toLowerCase()) {
      return;
    }
    if (_location != run.location) {
      _location = run.location;
      _restored.clear();
      _seen.clear();
      _starts.clear();
      _prefix = '';
      _end = 0;
      _page = -1;
    }
    final slots = <String, String>{};
    final ids = <String>{};
    for (final row in rows) {
      final key = songs
          ? _SongCoverSearch._identity(row)
          : textValue(row['rowKey']);
      if (row['browsable'] != !songs ||
          row['playable'] != songs ||
          textValue(row['id']).isEmpty ||
          !ids.add(textValue(row['id'])) ||
          textValue(row['title']).trim().isEmpty ||
          (songs ? key.isEmpty : !RegExp(r'^[0-9a-f]{32}$').hasMatch(key)) ||
          slots.containsKey(key)) {
        return;
      }
      slots[key] = playlist == null
          ? CoverStore.slot(section, row)
          : CoverStore.playlistTrackSlot(playlist, row);
    }
    final positions = slots.values.toList();
    final numbered = positions.every((value) => value.isNotEmpty);
    if (!numbered && rows.any((row) => row['position'] != null)) {
      return; // Partial positions do not prove a view.
    }
    // Back can show a numbered window in isolation, without the positions
    // or the preceding pages. For a continuous visit also bind the whole
    // ordered prefix. Its identity must not change when positions disappear.
    final later = run.page > 0;
    final overlap = _end - run._start;
    // Only a window already verified by _finalArtworkWindow can
    // cover the same rows. Keep their original display slots both
    // when browsing and during a confirmed artwork scan.
    final finalWindow =
        playlist != null &&
        !numbered &&
        overlap == rows.length &&
        !run.hasMore &&
        run.frame['atEnd'] != true &&
        run.displayTail;
    final chained =
        later &&
        run.fromBeginning &&
        run.canReturn &&
        run.page == _page + 1 &&
        _prefix.isNotEmpty &&
        run.end == run.rows.length &&
        run.end <= prefixLimit &&
        overlap >= 1 &&
        (overlap < rows.length || finalWindow) &&
        !slots.keys.skip(overlap).any(_seen.contains) &&
        !ids.any(_restored.containsKey) &&
        rows
            .take(overlap)
            .indexed
            .every(
              (e) => _LibraryRun._matches(e.$2, run.rows[run._start + e.$1]),
            );
    if (later && !numbered && !chained) return;
    String view(bool withPrefix) {
      final signature = sha256
          .convert(
            utf8.encode(
              jsonEncode([
                section,
                if (withPrefix) [_prefix, run.page, overlap],
                if (playlist != null) [playlist, r.library['title']],
                run.canReturn,
                run.hasMore,
                for (final (i, key) in slots.keys.indexed)
                  [key, rows[i]['title'], rows[i]['subtitle']],
              ]),
            ),
          )
          .toString();
      return r.covers.viewKey(r._coverScope, signature);
    }

    final key = view(chained);
    if (key.isEmpty) return;
    if (numbered && remember) {
      r.covers.rememberView(key, positions);
      if (chained) r.covers.rememberView(view(false), positions);
    }
    if (!later && run.rows.length != rows.length) return;
    _store = r.covers;
    if (!later) {
      _seen.clear();
      _restored.clear();
      _starts.clear();
    }
    _starts.putIfAbsent(key, () => chained ? _end : run._start);
    _page = run.page;
    _end = run.end;
    _prefix = later && !chained ? '' : key;
    _seen.addAll(slots.keys);
    for (var i = 0; i < rows.length; i++) {
      final index = run._start + i;
      final original = run.rows[index];
      final id = textValue(original['id']);
      final saved =
          _restored[id] ?? (view: key, index: i, size: rows.length, row: index);
      _restored[id] = saved;
      _restored[textValue(rows[i]['id'])] = saved;
    }
  }

  bool conflicts(_LibraryRun? run, Json row) {
    final entry = _restored[row['id']];
    return entry != null &&
        run?.location == _location &&
        _store?.conflictsThrough(_starts, entry.row) == true;
  }

  // For a fully unnumbered playlist the view signature is the only
  // available proof. Require the entire ordered prefix from the opening
  // screen, including at least one unique overlap at every transition.
  bool coversEntirePlaylist(_LibraryRun run) =>
      _location == run.location &&
      _prefix.isNotEmpty &&
      _end == run.rows.length &&
      _page == run.page &&
      run.rows.length <= prefixLimit &&
      run.rows.every((row) => row['position'] == null) &&
      _store?.conflictsThrough(_starts, _end) == false;

  String slot(
    _LibraryRun? run,
    Json row, {
    bool displayOnly = false,
    String? previousFor,
  }) {
    if (run == null ||
        run.expired ||
        run.location != _location ||
        !_restored.containsKey(row['id']) ||
        conflicts(run, row)) {
      return '';
    }
    final entry = _restored[row['id']]!;
    if (entry.row >= run.rows.length) return '';
    final original = run.rows[entry.row];
    if ((row['id'] == original['id'] ||
            run.live(entry.row)?['id'] == row['id']) &&
        original['position'] == row['position'] &&
        _LibraryRun._matches(original, row)) {
      if (previousFor != null) {
        if (!run.fromBeginning || previousFor.isEmpty) return '';
        return _store?.previousOpeningSlot(
              entry.view,
              entry.index,
              entry.size,
              previousFor,
            ) ??
            '';
      }
      return _store?.viewSlot(
            entry.view,
            entry.index,
            entry.size,
            unnumbered: displayOnly && run.fromBeginning,
          ) ??
          '';
    }
    return '';
  }
}

// Long Apple Music playlists sometimes lose every RecyclerView position
// after page zero. Build display-only slots from a numbered start and a
// chain of overlapping, verified pages. The chain commits to every earlier
// label, including versions. It is never fed into list alignment or taps.
class _PlaylistPreviews {
  _PlaylistPreviews(this.parent);
  final String parent;
  final _entries = <String, ({String identity, String slot})>{};
  final _counts = <String, int>{};
  final _chain = <String>[];
  late final pictures = _PlaylistOccurrences(parent);
  int _page = -1;

  String _next(String previous, String identity) => sha256
      .convert(utf8.encode('playlist-preview-v1:$previous:$identity'))
      .toString();

  void capture(_LibraryRun run) {
    final live = run._live;
    final start = run._start;
    final prefix = _chain.length;
    final keys = live.map(_SongCoverSearch._identity).toList();
    // Keep the position of a disabled track in the digest so one unavailable
    // item doesn't cut off unrelated previews. A playable song without a
    // complete credit is still insufficient evidence for an occurrence.
    for (final (i, row) in live.indexed) {
      if (keys[i].isNotEmpty || row['playable'] != false) continue;
      final marker = _ArtworkPlaylist._identity(row);
      if (marker.isNotEmpty) keys[i] = 'context:$marker';
    }
    pictures.capture(run, keys);
    if (run.expired ||
        run.page != _page + 1 ||
        live.length < 2 ||
        run.rows.length > _PreviewPages.prefixLimit ||
        run.end != run.rows.length ||
        run.end <= prefix) {
      return;
    }
    // A disabled row or missing credit still occupies space. Commit its
    // full, ordered signature to the prefix without making it a preview
    // target or an anchor for the next page.
    for (final (i, row) in live.indexed) {
      if (keys[i].isNotEmpty) continue;
      final context = _ArtworkPlaylist._identity(row);
      if (context.isEmpty) return;
      keys[i] = 'context:$context';
    }
    if (prefix == 0) {
      final first = live.first['position'];
      if (start != 0 ||
          first is! int ||
          live.indexed.any((e) => e.$2['position'] != first + e.$1)) {
        return;
      }
    } else {
      if (start >= prefix || !run.canReturn) return;
      // A repeated boundary label cannot identify where two windows meet.
      final anchor = keys.first;
      if (anchor.startsWith('context:') ||
          _counts[anchor] != 1 ||
          keys.lastIndexOf(anchor) != 0) {
        return;
      }
      for (var i = 0; i < prefix - start; i++) {
        if (!_LibraryRun._matches(run.rows[start + i], live[i])) return;
      }
    }
    _page = run.page;
    for (var i = prefix - start; i < live.length; i++) {
      final identity = keys[i];
      final previous = _chain.isEmpty ? parent : _chain.last;
      final position = live[i]['position'];
      _chain.add(_next(previous, '${position ?? "-"}:$identity'));
      _counts[identity] = (_counts[identity] ?? 0) + 1;
    }
    for (final (i, row) in live.indexed) {
      if (row['position'] != null || keys[i].startsWith('context:')) continue;
      final id = textValue(row['id']);
      final saved = (identity: keys[i], slot: _chain[start + i]);
      final previous = _entries[id];
      _entries[id] = previous == null || previous == saved
          ? saved
          : (identity: '', slot: '');
    }
  }

  String slot(String playlist, Json row) {
    if (parent != playlist) return '';
    final entry = _entries[row['id']];
    return entry != null &&
            _counts[entry.identity] == 1 &&
            entry.identity == _SongCoverSearch._identity(row)
        ? entry.slot
        : '';
  }
}

// A repeated song can rule out the original single-row chain. Keep a
// separate, display-only proof for that case. Nothing here is an action,
// a search target or a substitute for a live row position.
class _PlaylistOccurrences {
  _PlaylistOccurrences(this.parent);

  final String parent;
  final _indices = Map<Json, int>.identity();
  final _seen = <Object?>{};
  final _labels = <String>[];
  final _prefix = <String>[];
  final _pairs = <(String, String), int>{};
  final _neighbours = <(String, String, String), int>{};
  final _incomplete = <String>{};
  final _uncertain = <int>{};
  // A single overlap repeated inside either viewport is provisional only.
  // The return journey must independently span every such join and end
  // on the original numbered opening before any associations are written.
  final _joins = <({int first, int last})>{};
  bool get needsReturn => _joins.isNotEmpty;
  final _indicesByIdentity = <String, List<int>>{};
  int _previousStart = 0;
  int _page = -1;

  bool _overlaps(List<String> keys, int start) {
    final n = _labels.length - start;
    if (start < 0 || n < 1 || n >= keys.length) return false;
    for (var i = 0; i < n; ++i) {
      if (_labels[start + i] != keys[i]) return false;
    }
    if (keys.first.startsWith('context:')) return false;
    if (_indicesByIdentity[keys.first]?.length == 1 &&
        keys.lastIndexOf(keys.first) == 0) {
      return true;
    }
    if (n >= 2 &&
        keys[0] != keys[1] &&
        !keys[1].startsWith('context:') &&
        _pairs[(keys[0], keys[1])] == 1) {
      for (var j = 1; j + 1 < keys.length; j++) {
        if (keys[j] == keys.first && keys[j + 1] == keys[1]) return false;
      }
      return true;
    }
    // A song from much earlier in a long playlist may appear at the
    // seam. Never assign the shared row itself by this weaker proof.
    // Keep independent later rows only if the common span is unique in
    // each of the two actual windows, flanked by distinct neighbours.
    if (n > 2 || start < _previousStart + 2 || keys.length < n + 2) {
      return false;
    }
    final context = [
      _labels[start - 2],
      _labels[start - 1],
      ...keys.take(n + 2),
    ];
    if (context.any((k) => k.startsWith('context:'))) return false;
    final distinct = context.toSet().length;
    // A-B-A-B across a one- or two-song overlap is ambiguous on its
    // own. Only stage unrelated rows if a reverse window can later
    // confirm the entire repeated pair and two neighbours on each side.
    final last = start + n - 1;
    if (distinct != context.length &&
        last - _previousStart >= 5 &&
        _labels[last] == _labels[last - 2] &&
        _labels[last - 1] == _labels[last - 3] &&
        _labels[last] != _labels[last - 1]) {
      final left = _labels.sublist(_previousStart);
      final pair = _labels.sublist(last - 1);
      final neighbours = [
        ..._labels.getRange(last - 5, last - 3),
        ...keys.skip(n).take(2),
      ];
      if (neighbours.any((s) => s.startsWith('context:')) ||
          {...pair, ...neighbours}.length != 6 ||
          pair.any(
            (k) =>
                left.where((v) => v == k).length != 2 ||
                keys.skip(n).contains(k),
          ) ||
          _indicesByIdentity.containsKey(keys[n]) ||
          keys.lastIndexOf(keys[n]) != n) {
        return false;
      }
      _joins.add((first: last - 5, last: last + 2));
      for (var j = last - 3; j <= last; ++j) {
        _uncertain.add(j);
      }
      return true;
    }

    if (distinct != context.length) {
      // The outer song can repeat on the opposite side of a single
      // overlap. Keep the walk provisional only if both adjacent pairs
      // identify this join and the shared song is unique in each view.
      // No picture for the shared row. Require a separate return view
      // spanning both flanks and a return to the numbered opening.
      if (n != 1 ||
          distinct != 4 ||
          (context[0] != context[3] && context[1] != context[4]) ||
          _labels.indexOf(keys.first, _previousStart) != start ||
          keys.lastIndexOf(keys.first) != 0 ||
          _pairs[(context[1], context[2])] != 1 ||
          _pairs.containsKey((context[2], context[3]))) {
        return false;
      }
      _joins.add((first: start - 2, last: start + 2));
      _uncertain.add(start);
      return true;
    }
    if (n == 1) {
      final left = _labels.indexOf(keys.first, _previousStart) != start;
      final right = keys.lastIndexOf(keys.first) != 0;
      if (left && right) return false;
      if (left || right) {
        _joins.add((first: start - 2, last: start + 2));
        return true;
      }
    }
    for (var j = 0; j < n; j++) {
      final id = keys[j];
      if (_labels.indexOf(id, _previousStart) != start + j ||
          _labels.lastIndexOf(id) != start + j ||
          keys.indexOf(id) != j ||
          keys.lastIndexOf(id) != j) {
        return false;
      }
    }
    for (var j = start; j < _labels.length; j++) {
      _uncertain.add(j);
    }
    return true;
  }

  void capture(_LibraryRun run, List<String> keys) {
    final rows = run._live;
    final start = run._start;
    final prefix = _labels.length;
    if (run.expired ||
        !run.assisted ||
        run.filtering ||
        run.checkOnly ||
        !run.fromBeginning ||
        run.page != _page + 1 ||
        run.end != run.rows.length ||
        run.end <= prefix ||
        run.end > _PreviewPages.prefixLimit ||
        keys.length < 2 ||
        keys.contains('') ||
        run.frame['appleSongQuery'] != null ||
        run.frame['scopeEpoch'] != run._first['scopeEpoch'] ||
        !_LibraryRun._controlId(run.frame['backId']) ||
        !_seen.add(run.frame['revision'])) {
      return;
    }
    if (prefix == 0) {
      final first = rows.first['position'];
      if (start != 0 ||
          first is! int ||
          first < 0 ||
          !_LibraryRun._controlId(run.parent) ||
          !_seen.add(run.parent) ||
          rows.indexed.any((e) => e.$2['position'] != first + e.$1)) {
        return;
      }
    } else if (!run.canReturn ||
        rows.any((row) => row['position'] != null) ||
        !_overlaps(keys, start)) {
      return;
    }
    for (final id in [
      run.frame['backId'],
      if (run.hasMore) run.frame['parent'],
      if (run.canReturn) run.frame['previousId'],
      for (final row in rows) row['id'],
    ]) {
      if (!_LibraryRun._controlId(id) || !_seen.add(id)) return;
    }
    _page = run.page;
    _previousStart = start;
    for (var i = prefix - start; i < rows.length; i++) {
      final k = keys[i];
      final n = start + i;
      final previous = n == 0 ? parent : _prefix.last;
      _prefix.add(
        sha256
            .convert(
              utf8.encode(
                'playlist-occurrence:1:$previous:${rows[i]['position']}:$k',
              ),
            )
            .toString(),
      );
      _indices[run.rows[n]] = n;
      (_indicesByIdentity[k] ??= []).add(n);
      _labels.add(k);
      if (n == 0) continue;
      final pair = (_labels[n - 1], k);
      _pairs[pair] = (_pairs[pair] ?? 0) + 1;
      if (n == 1) continue;
      final context = (_labels[n - 2], _labels[n - 1], k);
      _neighbours[context] = (_neighbours[context] ?? 0) + 1;
      if (context.$1 == context.$2 ||
          context.$2 == k ||
          context.$1 == k ||
          _neighbours[context] != 1) {
        _incomplete.add(context.$2);
      }
    }
  }

  // An unrelated run of repeats elsewhere does not disqualify every
  // appearance. Require a unique ordered neighbourhood. If the three
  // rows are themselves repeated, a five- or seven-row run can still
  // disambiguate the centre. The return window must contain it in full.
  int radius(int i) {
    final key = _labels[i];
    if (_uncertain.contains(i) ||
        key == _labels.first ||
        key == _labels.last ||
        i == 0 ||
        i + 1 >= _labels.length ||
        key.startsWith('context:') ||
        _labels[i - 1].startsWith('context:') ||
        _labels[i + 1].startsWith('context:')) {
      return 0;
    }
    if (!_incomplete.contains(key) &&
        _neighbours[(_labels[i - 1], key, _labels[i + 1])] == 1) {
      return 1;
    }
    final indices = _indicesByIdentity[key]!;
    if (indices.length > 64) return 0;
    for (final distance in const [2, 3]) {
      if (i < distance || i + distance >= _labels.length) return 0;
      final context = _labels.sublist(i - distance, i + distance + 1);
      // A, B, A alone has no direction. One mirrored pair is safe only
      // with distinct outer anchors and a single centre in that window.
      final mirror = _labels[i - 1] == _labels[i + 1] && _labels[i - 1] != key;
      if (context.any((k) => k.startsWith('context:')) ||
          context.toSet().length != context.length - (mirror ? 1 : 0)) {
        return 0;
      }
      if (!indices.any(
        (at) =>
            at != i &&
            at >= distance &&
            at + distance < _labels.length &&
            context.indexed.every((e) => _labels[at - distance + e.$1] == e.$2),
      )) {
        return distance;
      }
    }
    return 0;
  }

  // A copy of the first song or an uncertain one-row seam cannot be
  // restored by a simple prefix. Accept a display slot only when a
  // full return pass is already required and this five-track context
  // singles out a non-adjacent second occurrence. The return must
  // independently include both flanks before any JPEG can be linked.
  bool _returnOnly(int i) {
    if (!needsReturn || i < 2 || i + 2 >= _labels.length) return false;
    final label = _labels[i];
    final matches = _indicesByIdentity[label]!;
    if (matches.length != 2 ||
        matches.last != i ||
        matches.first + 4 >= i ||
        label == _labels.last ||
        _uncertain.contains(i - 1) ||
        _uncertain.contains(i + 1) ||
        (label != _labels.first && !_uncertain.contains(i))) {
      return false;
    }
    final window = _labels.sublist(i - 2, i + 3);
    if (window.toSet().length != 5 ||
        window.any((s) => s.startsWith('context:'))) {
      return false;
    }
    final earlier = matches.first;
    return (earlier == 0 || _labels[earlier - 1] != _labels[i - 1]) &&
        _labels[earlier + 1] != _labels[i + 1];
  }

  // Two adjacent rows with identical credits might be different recordings.
  // Their order cannot distinguish them, but a single fresh view may supply
  // the *same* picture for both. Return the first index, never a control.
  int? pairAt(int i) {
    final key = _labels[i];
    final indices = _indicesByIdentity[key]!;
    if (indices.length != 2 ||
        indices.last != indices.first + 1 ||
        indices.first < 2 ||
        indices.last + 2 >= _labels.length ||
        indices.any(_uncertain.contains)) {
      return null;
    }
    final start = indices.first;
    final context = _labels.sublist(start - 2, start + 4);
    if (context.any((k) => k.startsWith('context:')) ||
        context.toSet().length != 5) {
      return null;
    }
    return start;
  }

  String slot(
    _LibraryRun run,
    Json row, {
    bool complete = false,
    bool shared = false,
  }) {
    final i = _indices[row];
    if (i == null ||
        i >= run.rows.length ||
        i == 0 ||
        run.scope.isEmpty ||
        run.frame['scopeEpoch'] != run._first['scopeEpoch'] ||
        i >= _labels.length ||
        row['position'] != null ||
        run.expired ||
        run.filtering ||
        run.checkOnly ||
        !identical(run.rows[i], row) ||
        complete && (_prefix.length != run.rows.length || run.hasMore)) {
      return '';
    }
    final key = _labels[i];
    if (_SongCoverSearch._identity(row) != key) return '';
    // Only a live photo on the actual final row can populate this slot.
    // It has no following neighbour, so require the entire ordered list,
    // a unique ending and two distinct preceding tracks. Never use it to
    // match a returned image or a picture from a different list.
    if (i == _labels.length - 1) {
      if (complete ||
          i < 2 ||
          run.hasMore ||
          run.end != run.rows.length ||
          run.rows.length != _prefix.length ||
          _uncertain.contains(i) ||
          _indicesByIdentity[key]!.length != 1) {
        return '';
      }
      final ending = _labels.sublist(i - 2);
      if (ending.toSet().length != 3 ||
          ending.any((k) => k.startsWith('context:'))) {
        return '';
      }
      final proof = needsReturn ? 'double' : 'direct';
      return sha256
          .convert(utf8.encode('playlist-end:1:$proof:${_prefix.last}'))
          .toString();
    }
    if (radius(i) == 0) {
      if (!shared || run.hasMore || run.rows.length != _prefix.length) {
        return '';
      }
      if (_returnOnly(i)) {
        return sha256
            .convert(utf8.encode('playlist-return:1:$i:${_prefix.last}'))
            .toString();
      }
      final first = pairAt(i);
      if (first == null) return '';
      return sha256
          .convert(utf8.encode('playlist-shared:1:$i:${_prefix.last}'))
          .toString();
    }
    if (needsReturn) {
      if (run.hasMore || run.rows.length != _prefix.length) return '';
      // Distinct namespace from ordinary prefixes. A cold phone can only
      // reuse this display proof after observing the same complete order.
      return sha256
          .convert(utf8.encode('playlist-double-pass:1:$i:${_prefix.last}'))
          .toString();
    }
    // Bind the full prefix and up to three following neighbours. Use the
    // shorter proof only at a confirmed end, never a partial viewport.
    final through = min(i + 3, _prefix.length - 1);
    if (through < i + 3 && (run.hasMore || run.rows.length != _prefix.length)) {
      return '';
    }
    return sha256
        .convert(utf8.encode('playlist-photo:1:$i:${_prefix[through]}'))
        .toString();
  }
}

typedef _CoverTarget = ({String title, String artist, String slot});

// Snapshot only display proofs, never a collection ID or a playback target.
// Reopen the playlist and compare the entire prefix before saving any hits.
class _PlaylistCoverReturn {
  _PlaylistCoverReturn(Remote r)
    : scroll = r.listScrollLocation!,
      page = r.page,
      rows = [
        for (final item in r.libraryRows)
          (_SongCoverSearch._identity(item), r._previewSlot(item)),
      ];

  final int page;
  final Object scroll;
  final List<(String, String)> rows;

  bool matches(Remote r) {
    final items = r.libraryRows;
    if (items.length > rows.length) return false;
    for (var i = 0; i < items.length; i++) {
      final row = items[i];
      if (rows[i].$1.isEmpty ||
          rows[i].$1 != _SongCoverSearch._identity(row) ||
          rows[i].$2 != r._previewSlot(row)) {
        return false;
      }
    }
    return true;
  }
}

// Both cover actions use the same first-page, scope and folder checks.
// No row can grant a playback action. A receipt belongs to one read only.
mixin _CoverReads {
  bool active(Remote r);
  int get pageLimit;
  // One-playlist checks can return to their starting folder. Its old
  // handle is never valid on a freshly requested Playlists page.
  Set<String>? _playlistHandles;
  Completer<bool>? _pending;
  String _revision = '';

  void finish(bool ok) {
    final c = _pending;
    if (c != null && !c.isCompleted) c.complete(ok);
  }

  void observe(Remote r, Json next) {
    if (_pending == null) return;
    if (!active(r)) {
      finish(false);
      return;
    }
    if (next['loading'] == true || next['revision'] == _revision) return;
    finish(
      identical(r.library, next) &&
          r._run?.assisted == true &&
          r._run?.fromBeginning == true &&
          next['page'] == 0 &&
          next['scopeSource'] == Remote.appleMusic &&
          next['scopeEpoch'] == r.state['sourceEpoch'],
    );
  }

  Future<bool> _read(Remote r, Json request) async {
    if (!active(r) || r.libraryLoading) return false;
    _revision = textValue(r.library['revision']);
    final arrival = _pending = Completer<bool>();
    r._libraryIntent = false;
    if (!await r._browse(request, null, () => active(r)) || !active(r)) {
      _pending = null;
      return false;
    }
    final ok = await arrival.future.timeout(
      this is _ArtworkSync
          ? _ArtworkSync.bridgeLimit
          : const Duration(seconds: 22),
      onTimeout: () => false,
    );
    _pending = null;
    return ok &&
        active(r) &&
        !r.libraryLoading &&
        textValue(r.library['requestedParent']) == textValue(request['parent']);
  }

  Future<bool> _list(Remote r) async =>
      await _read(r, {'section': 'Playlists'}) &&
      r.appleSection == 'Playlists' &&
      r.appleLayout == 'playlists' &&
      r.library['title'] == 'Playlists';

  // Only fresh rows with explicit positions can authorize a folder read.
  // A missing position on Back may restore an image, never an action.
  Future<bool> _open(Remote r, String slot, String label) async {
    if (!await _list(r)) return false;
    final run = r._run!;
    Json? item;
    for (int step = 0; step <= pageLimit; step++) {
      if (step > 0 &&
          (!active(r) ||
              !await r._moveList(
                run,
                forward: true,
                stillRequested: () => active(r),
              ))) {
        return false;
      }
      if (!active(r) ||
          !identical(run, r._run) ||
          run.page != step ||
          r.library['scopeSource'] != Remote.appleMusic ||
          r.library['scopeEpoch'] != r.state['sourceEpoch']) {
        return false;
      }
      final matches = run._live
          .where(
            (row) =>
                row['browsable'] == true &&
                row['playable'] == false &&
                row['title'] == label &&
                CoverStore.slot('Playlists', row) == slot,
          )
          .toList();
      if (matches.length == 1) {
        item = matches.single;
        break;
      }
      if (matches.isNotEmpty || !run.hasMore) return false;
    }
    if (item == null) return false;
    final id = textValue(item['id']);
    if (!_LibraryRun._controlId(id) ||
        !active(r) ||
        _playlistHandles?.add(id) == false) {
      return false;
    }
    r._collectionCover = {
      'title': label,
      'artist': item['subtitle'],
      'id': id,
      'section': 'Playlists',
      if (r._firstFavourite(item)) 'firstFavourite': true,
      'playlistPage': run.page,
      'thumbKey': item['thumbKey'],
      'slot': slot,
    };
    if (!await _read(r, {'parent': id}) ||
        !r._matchesCollection ||
        r.library['albumTracks'] == true ||
        r._collectionCover?['title'] != label) {
      return false;
    }
    return active(r);
  }
}

/// One foreground request to find artwork hidden by Apple Music's controls.
/// Only ordinary, checked Downloaded pages are used. Do not keep any action
/// IDs from the original playlist or use a search result to select music.
class _CoverBatch with _CoverReads {
  // A long trip to an opened playlist is shared by all four track lookups.
  // Looking up folder tiles requires a separate trip for each one. Budget
  // these separately so a deep selection cannot start four long walks.
  static const maxPlaylistPage = 16;
  static const maxReturnPages = 24;
  static int folderLimit(int page) => page <= 3
      ? 4
      : page <= 7
      ? 2
      : 1;

  _CoverBatch(
    this.player,
    this.scope,
    this.playlist,
    this.title,
    this.tracks,
    this.pageLimit, {
    this.songs,
    this.detail,
  });
  final _SongCoverReturn? songs;
  final _PlaylistCoverReturn? detail;
  final String player;
  final String scope;
  final String playlist;
  final String title;
  final List<_CoverTarget> tracks;
  @override
  final int pageLimit;
  bool get folders => songs == null && playlist.isEmpty;
  final age = Stopwatch()..start();
  int index = 0;
  int found = 0;
  @override
  bool active(Remote r) =>
      r._coverBatchRead == this &&
      !r._disposed &&
      r._tab == 1 &&
      r._foreground &&
      r._previews &&
      r.canWake &&
      r.can('canBrowse') &&
      r.assistedReady &&
      r.scope == scope &&
      r._coverScope == player &&
      !r.mutationPending &&
      !r._cancelling &&
      !r.libraryInvalidated &&
      age.elapsed < const Duration(seconds: 90);

  Future<bool> run(Remote r) async {
    r._collectionCover = null;
    if (songs case final view?) return _songs(r, view);
    if (folders) {
      for (final target in tracks) {
        index++;
        if (!await _open(r, target.slot, target.title)) return false;
        if (r.collectionCover != null) found++;
        r._collectionCover = null;
      }
      index++;
      if (!await _list(r)) return false;
      await r.covers.settled;
      return active(r);
    }
    if (!await _read(r, {'section': 'Songs'}) ||
        !r.hasSongSearch ||
        r.songQuery.isNotEmpty) {
      return false;
    }
    final images = <String, String>{};
    for (final track in tracks) {
      if (!active(r)) return false;
      index++;
      // A search can include live versions, remixes and other artists.
      // Only the exact title and artist on a complete page can contribute.
      if (!await _read(r, {
            'parent': _LibraryRun.searchSongs,
            'songQuery': track.title,
          }) ||
          !r.hasSongSearch ||
          r.songQuery != track.title) {
        return false;
      }
      if (r.listHasMore || r._run!.canReturn) continue;
      final page = r.libraryRows;
      if (page.any((row) => _SongCoverSearch._identity(row).isEmpty)) continue;
      final exact = page.where(
        (row) => row['title'] == track.title && row['subtitle'] == track.artist,
      );
      if (exact.length != 1) continue;
      final hit = exact.single;
      final hash = textValue(hit['thumbKey']);
      if (hash.isEmpty ||
          r.covers.lookup(player, hash) == null ||
          r.covers.lookup(player, '', slot: track.slot) != null) {
        continue;
      }
      images[track.slot] = hash;
    }
    if (!active(r)) return false;
    index++;
    if (!await _open(r, playlist, title)) return false;
    final fresh = r._run!;
    final view = detail!;
    for (var step = 0; step <= view.page; step++) {
      if (!active(r) ||
          !identical(fresh, r._run) ||
          fresh.page != step ||
          !r._matchesCollection ||
          r._collectionCover?['slot'] != playlist ||
          r.library['albumTracks'] == true ||
          r.library['scopeSource'] != Remote.appleMusic ||
          r.library['scopeEpoch'] != r.state['sourceEpoch'] ||
          !view.matches(r)) {
        return false;
      }
      if (view.rows.length == fresh.rows.length) {
        fresh.scrollLocation = view.scroll;
        return _save(r, images);
      }
      if (step == view.page ||
          !fresh.hasMore ||
          !await r._moveList(
            fresh,
            forward: true,
            stillRequested: () => active(r),
          )) {
        return false;
      }
    }
    return false;
  }

  Future<bool> _save(Remote r, Map<String, String> images) async {
    for (final entry in images.entries) {
      if (r.covers.lookup(player, '', slot: entry.key) != null) continue;
      r.covers.acceptPreview(player, entry.value, '', slot: entry.key);
      if (r.covers.lookup(player, '', slot: entry.key) != null) found++;
    }
    await r.covers.settled;
    return active(r);
  }

  Future<bool> _songs(Remote r, _SongCoverReturn view) async {
    final images = <String, String>{};
    final pairs = <int, List<String>>{};
    for (final target in tracks) {
      if (!active(r) || !r.hasSongSearch) return false;
      index++;
      if (images.containsKey(target.slot)) continue;
      if (!await _read(r, {
            'parent': _LibraryRun.searchSongs,
            'songQuery': target.title,
          }) ||
          !r.hasSongSearch ||
          r.songQuery != target.title) {
        return false;
      }
      // The search can include remixes, live versions and matches on the
      // artist. Match complete identities only on a complete page.
      if (r.listHasMore || r._run!.canReturn) continue;
      final results = r.libraryRows;
      if (results.any((row) => _SongCoverSearch._identity(row).isEmpty)) {
        continue;
      }
      final identity = view.rows
          .singleWhere((row) => row.slot == target.slot)
          .identity;
      // A full search can contain another requested title with a suffix.
      // Reuse only an identical *unique* row in both lists. An equal-title
      // pair always requires its own complete query and neighbour checks.
      for (final other in tracks.skip(index)) {
        if (!other.title.startsWith('${target.title} ') ||
            images.containsKey(other.slot)) {
          continue;
        }
        final id = view.rows.singleWhere((s) => s.slot == other.slot).identity;
        if (view.indices[id]?.length != 1) continue;
        final exact = results.where(
          (row) => _SongCoverSearch._identity(row) == id,
        );
        if (exact.length != 1) continue;
        final key = textValue(exact.single['thumbKey']);
        if (key.isNotEmpty && r.covers.lookup(player, key) != null) {
          images[other.slot] = key;
        }
      }
      final matches = results
          .where((row) => _SongCoverSearch._identity(row) == identity)
          .toList();
      final pair = view.pairStart(identity);
      if (pair != null) {
        // Never fill a pair from one pictured row or a partial group.
        if (matches.length != 2 ||
            !identical(matches.first, results.first) ||
            !identical(matches.last, results[1])) {
          continue;
        }
        final keys = matches.map((row) => textValue(row['thumbKey'])).toList();
        if (keys.first != keys.last &&
            keys.every((key) => r.covers.lookup(player, key) != null)) {
          pairs[pair] = keys;
        }
        continue;
      }
      if (matches.length != 1) continue;
      final key = textValue(matches.single['thumbKey']);
      if (key.isNotEmpty && r.covers.lookup(player, key) != null) {
        images[target.slot] = key;
      }
    }

    index++;
    if (!await _read(r, {'parent': _LibraryRun.searchSongs, 'songQuery': ''}) ||
        !r.hasSongSearch ||
        r.songQuery.isNotEmpty) {
      return false;
    }
    // Clearing the filter can leave Apple Music at the very top without
    // emitting a scroll range. One ordinary section read can recover it.
    // Never retry a changed order, a failed request or an interrupted job.
    if (view.missingNumbers(r.libraryRows) &&
        (!await _read(r, {'section': 'Songs'}) ||
            !r.hasSongSearch ||
            r.songQuery.isNotEmpty)) {
      return false;
    }
    final fresh = r._run!;
    for (var step = 0; step <= pageLimit; step++) {
      if (!active(r) ||
          !identical(r._run, fresh) ||
          !r.hasSongSearch ||
          r.songQuery.isNotEmpty ||
          fresh.page != step ||
          !view.matches(fresh.rows)) {
        return false;
      }
      if (fresh.rows.length == view.rows.length) {
        // PageStorage may restore only the offset. Every live control and
        // its revision belongs to the newly issued unfiltered list.
        fresh.scrollLocation = view.scroll;
        for (final entry in pairs.entries) {
          // Reject a conflicting before, after, or saved picture for either
          // member. Never overwrite an image or reuse an inferred row ID.
          final start = entry.key;
          final keys = entry.value;
          bool agrees(int k) {
            final row = view.rows[start + k];
            final live = textValue(fresh.rows[start + k]['thumbKey']);
            final saved = r.covers.lookup(player, '', slot: row.slot);
            return (row.key.isEmpty || row.key == keys[k]) &&
                (live.isEmpty || live == keys[k]) &&
                (saved == null ||
                    listEquals(saved, r.covers.lookup(player, keys[k])));
          }

          if (!agrees(0) || !agrees(1)) continue;
          for (final (k, key) in keys.indexed) {
            images[view.rows[start + k].slot] = key;
          }
        }
        return _save(r, images);
      }
      if (step == pageLimit ||
          !fresh.hasMore ||
          !await r._moveList(
            fresh,
            forward: true,
            stillRequested: () => active(r),
          )) {
        return false;
      }
    }
    return false;
  }
}

extension LibraryCovers on Remote {
  bool get findingCovers => _coverBatchRead != null;
  String get coverProgress {
    final job = _coverBatchRead;
    if (job == null) return '';
    if (job.index == 0) return 'Opening Downloads…';
    if (job.index > job.tracks.length) {
      if (job.songs != null) return 'Returning to All songs…';
      return job.folders ? 'Returning to Playlists…' : 'Returning to playlist…';
    }
    return 'Finding covers · ${job.index} of ${job.tracks.length}';
  }

  _CoverBatch? _missingTracks({List<int> visible = const []}) {
    if (_run?.filtering == true) return null;
    if (appleSection == 'Songs') return _missingSongs(visible);
    final depth = _run?.furthestPage ?? page;
    if (appleSection == 'Playlists' &&
        appleLayout == 'playlists' &&
        _coverSection &&
        canWake &&
        fromBeginning &&
        depth <= _CoverBatch.maxPlaylistPage &&
        library['scopeSource'] == Remote.appleMusic &&
        library['scopeEpoch'] == state['sourceEpoch']) {
      final rows = libraryRows;
      final targets = <_CoverTarget>[];
      final limit = _CoverBatch.folderLimit(depth);
      for (final i in <int>{
        for (final i in visible)
          if (i >= 0 && i < rows.length) i,
        for (var i = 0; i < rows.length; i++) i,
      }) {
        final row = rows[i];
        final title = textValue(row['title']);
        final slot = _previewSlot(row);
        if (slot.isEmpty ||
            title.trim().isEmpty ||
            title.length >= 128 ||
            row['browsable'] != true ||
            row['playable'] != false ||
            textValue(row['thumbKey']).isNotEmpty ||
            thumbnail(row) != null ||
            rows.where((other) => other['title'] == title).length != 1) {
          continue;
        }
        targets.add((title: title, artist: '', slot: slot));
        if (targets.length == limit) break;
      }
      return targets.isEmpty
          ? null
          : _CoverBatch(_coverScope, scope, '', '', targets, depth);
    }
    final parentPage = _collectionCover?['playlistPage'];
    if (_disposed ||
        !_foreground ||
        _tab != 1 ||
        !_previews ||
        !canWake ||
        !can('canBrowse') ||
        !assistedReady ||
        !_matchesCollection ||
        !fromBeginning ||
        libraryInvalidated ||
        library['albumTracks'] == true ||
        library['scopeSource'] != Remote.appleMusic ||
        library['scopeEpoch'] != state['sourceEpoch'] ||
        _collectionCover?['section'] != 'Playlists' ||
        parentPage is! int ||
        parentPage < 0 ||
        parentPage > _CoverBatch.maxPlaylistPage) {
      return null;
    }
    final parent = textValue(_collectionCover?['slot']);
    if (parent.isEmpty ||
        libraryRows.length > 350 ||
        page + parentPage > _CoverBatch.maxReturnPages ||
        _run?.end != libraryRows.length) {
      return null;
    }
    final source = libraryRows;
    final seen = <String>{};
    final repeated = <String>{};
    for (final row in source) {
      final label = textValue(row['title']);
      if (!seen.add(label)) repeated.add(label);
    }
    final tracks = <_CoverTarget>[];
    final order = <int>{
      for (final i in visible)
        if (i >= 0 && i < source.length) i,
      for (var i = 0; i < source.length; i++) i,
    };
    for (final i in order) {
      final row = source[i];
      if (textValue(row['thumbKey']).isNotEmpty) continue;
      final title = textValue(row['title']);
      final artist = textValue(row['subtitle']);
      final slot = _previewSlot(row);
      if (slot.isEmpty ||
          !Remote.validSongQuery(title) ||
          repeated.contains(title) ||
          title.isEmpty ||
          artist.trim().isEmpty ||
          artist.length >= 64 ||
          _SongCoverSearch._identity(row).isEmpty ||
          thumbnail(row) != null) {
        continue;
      }
      tracks.add((title: title, artist: artist, slot: slot));
      if (tracks.length == 4) break;
    }
    return tracks.isEmpty
        ? null
        : _CoverBatch(
            _coverScope,
            scope,
            parent,
            textValue(_collectionCover?['title']),
            tracks,
            parentPage,
            detail: _PlaylistCoverReturn(this),
          );
  }

  // Read at most four titles from the most recently loaded songs first.
  // Stop before a long return would leave the phone busy for minutes.
  _CoverBatch? _missingSongs(List<int> visible) {
    final run = _run;
    if (run == null ||
        !_coverSection ||
        !hasSongSearch ||
        songQuery.isNotEmpty ||
        !fromBeginning ||
        page > _CoverBatch.maxReturnPages ||
        run.end != run.rows.length ||
        run.rows.isEmpty ||
        run.rows.length > 350) {
      return null;
    }
    final view = _SongCoverReturn(run);
    for (final row in view.rows) {
      if (row.slot.isEmpty || row.identity.isEmpty) return null;
    }
    final targets = <_CoverTarget>[];
    final titles = <String>{};
    final priority = <int>{
      for (final i in visible)
        if (i >= 0 && i < run.rows.length) i,
    };
    final order = <int>{
      ...priority,
      for (int i = run.rows.length - 1; i >= 0; i--) i,
    };
    for (final i in order) {
      final row = run.rows[i];
      final saved = view.rows[i];
      final title = textValue(row['title']);
      if (saved.key.isNotEmpty ||
          (view.indices[saved.identity]!.length != 1 &&
              view.pairStart(saved.identity) == null) ||
          !Remote.validSongQuery(title) ||
          thumbnail(row) != null ||
          !titles.add(title)) {
        continue;
      }
      targets.add((
        title: title,
        artist: textValue(row['subtitle']),
        slot: saved.slot,
      ));
      if (targets.length == 4) break;
    }
    final indices = {for (final (i, row) in view.rows.indexed) row.slot: i};
    targets.sort((a, b) {
      final left = indices[a.slot]!;
      final right = indices[b.slot]!;
      if (priority.contains(left) != priority.contains(right)) {
        return priority.contains(left) ? -1 : 1;
      }
      return left.compareTo(right);
    });
    return targets.isEmpty
        ? null
        : _CoverBatch(_coverScope, scope, '', '', targets, page, songs: view);
  }

  int get missingLibraryCovers => _missingTracks()?.tracks.length ?? 0;

  void _endCoverRead() {
    _pauseArtwork();
    final job = _coverBatchRead;
    if (job == null) return;
    _coverBatchRead = null;
    _libraryIntent = false;
    job.finish(false);
  }

  void stopFindingCovers() {
    _endCoverRead();
    _notifyCoverResult();
  }

  Future<int?> findLibraryCovers(
    Object location, {
    List<int> visible = const [],
    void Function()? onInterrupted,
  }) async {
    if (busy ||
        libraryLoading ||
        location != listLocation ||
        _lyricRequest != null) {
      return null;
    }
    final job = _missingTracks(visible: visible);
    if (job == null) return null;
    _coverBatchRead = job;
    _lastSection = job.songs != null ? 'Songs' : 'Playlists';
    try {
      if (await job.run(this)) return job.found;
      if (identical(_coverBatchRead, job) &&
          _tab == 1 &&
          _foreground &&
          !_disposed &&
          authorized &&
          job.scope == scope &&
          job.player == _coverScope &&
          !mutationPending &&
          !libraryInvalidated &&
          error == null) {
        onInterrupted?.call();
      }
      return null;
    } finally {
      if (_coverBatchRead == job) stopFindingCovers();
    }
  }
}
