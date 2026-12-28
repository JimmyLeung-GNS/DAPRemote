part of 'remote.dart';

// The optional Mango browser and the direct shared Music folder are different
// sources of pictures. A browser thumbnail is tied to its exact provider row.
extension LibraryArtwork on Remote {
  bool get _mangoBrowserCovers =>
      _musicPreviews && hasMangoCategories && can('canReadMangoCovers');

  bool get _mangoArtworkPage {
    final run = _run;
    return _mangoBrowserCovers &&
        run != null &&
        !run.expired &&
        run.scope == scope &&
        !musicPage &&
        !libraryInvalidated &&
        library['scopeSource'] == Remote.mango &&
        library['scopeEpoch'] == state['sourceEpoch'] &&
        textValue(state['sourceEpoch']).isNotEmpty &&
        (run.assisted
            ? library['mangoPlaylist'] == true && assistedReady
            : library['revision'] == state['sourceEpoch']);
  }

  String _mangoSlot(Json row) {
    final run = _run!;
    final id = textValue(row['id']);
    if (run.assisted) {
      final position = row['position'];
      if (library['mangoPlaylist'] != true ||
          library.containsKey('mangoPlaylistSize') ||
          library['title'] != 'Mango playlists' ||
          !id.startsWith('mango-ui:') ||
          row['browsable'] != true ||
          row['playable'] != false ||
          row['subtitle'] != 'Existing playlist' ||
          textValue(row['title']).trim().isEmpty ||
          position is! int ||
          position < 1 ||
          !run.uniquePictureKey(textValue(row['rowKey'])) ||
          !RegExp(r'^[a-f0-9]{32}$').hasMatch(textValue(row['rowKey']))) {
        return '';
      }
      return sha256
          .convert(
            utf8.encode(
              jsonEncode([
                'mango-playlist-picture-v1',
                scope,
                position,
                row['rowKey'],
                row['title'],
              ]),
            ),
          )
          .toString();
    }
    if (id.isEmpty ||
        textValue(row['title']).trim().isEmpty ||
        row['uiAssisted'] == true ||
        textValue(library['parent']).isEmpty ||
        id.startsWith('music:') ||
        id.startsWith('mango-ui:')) {
      return '';
    }
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              'mango-browser-cover-v1',
              scope,
              run.continuation,
              library['parent'],
              id,
              row['title'],
              row['subtitle'],
              row['playable'],
              row['browsable'],
            ]),
          ),
        )
        .toString();
  }

  Uint8List? _mangoThumbnail(Json row) {
    if (!_mangoArtworkPage || !_run!.ownsPictureRow(row)) return null;
    final slot = _mangoSlot(row);
    if (slot.isEmpty) return null;
    if (row.containsKey('thumbKey')) {
      return covers.lookup(_coverScope, textValue(row['thumbKey']));
    }
    return covers.lookup(_coverScope, '', slot: slot);
  }

  void _startMangoPicture(Json item, Json displayRow) {
    _openingMangoPicture = null;
    if (!_mangoArtworkPage ||
        !_run!.ownsPictureRow(displayRow) ||
        !_LibraryRun._matches(displayRow, item) ||
        item.containsKey('thumbKey') ||
        displayRow.containsKey('thumbKey') ||
        item['playable'] != false ||
        displayRow['position'] != item['position']) {
      return;
    }
    final slot = _mangoSlot(displayRow);
    if (slot.isNotEmpty) {
      _openingMangoPicture = (
        parent: textValue(item['id']),
        title: textValue(item['title']),
        slot: slot,
      );
    }
  }

  bool get _allowQueueHints =>
      _queuePreviews &&
      can('canReadLibraryQueueCovers') &&
      !libraryInvalidated &&
      assistedReady &&
      _run?.assisted == true &&
      _run?.expired == false &&
      _run?.scope == scope &&
      !(_run?.checkOnly ?? true) &&
      library['scopeSource'] == state['source'] &&
      library['scopeEpoch'] == state['sourceEpoch'] &&
      textValue(state['sourceEpoch']).isNotEmpty &&
      (_mangoArtworkPage && library['mangoPlaylistSize'] is int ||
          _previews &&
              appleLayout == 'tracks' &&
              library['albumTracks'] != true &&
              songQuery.isEmpty &&
              (appleSection == 'Songs' || _matchesCollection));

  // Queue hints are illustrative only. They can't replace a personal or
  // provider image, seed an automatic repair, or select a recording.
  Uint8List? queueIllustration(Json row) {
    if (!row.containsKey('queueThumbKey') ||
        row.containsKey('thumbKey') ||
        row['playable'] != true ||
        row['browsable'] != false ||
        !_allowQueueHints ||
        !_run!.ownsPictureRow(row)) {
      return null;
    }
    return covers.lookup(_coverScope, textValue(row['queueThumbKey']));
  }

  void _readBrowserPictures(Json frame) {
    final run = _run;
    if (run == null ||
        run.checkOnly ||
        identical(_browserPreviewFrame, run.frame) ||
        frame['loading'] == true ||
        !run.sameFrame(frame)) {
      return;
    }
    final mango = _mangoArtworkPage;
    final hints = _allowQueueHints;
    if (!mango && !hints) return;
    final rows = objects(frame['items']);
    for (final (i, row) in rows.indexed) {
      if (row['thumbKey'] != run._live[i]['thumbKey'] ||
          row['queueThumbKey'] != run._live[i]['queueThumbKey']) {
        return;
      }
    }
    final native = mango && !run.assisted;
    for (final row in rows) {
      if (native && _mangoSlot(row).isNotEmpty && row.containsKey('thumb')) {
        covers.accept(
          _coverScope,
          textValue(row['thumbKey']),
          textValue(row['thumb']),
        );
      }
      if (hints &&
          !row.containsKey('thumbKey') &&
          row.containsKey('queueThumb')) {
        covers.accept(
          _coverScope,
          textValue(row['queueThumbKey']),
          textValue(row['queueThumb']),
        );
      }
    }
    var missing = false;
    String? sample;
    for (final row in rows) {
      final slot = native ? _mangoSlot(row) : '';
      if (native && slot.isEmpty) continue;
      if (!native && (!hints || row.containsKey('thumbKey'))) continue;
      final key = textValue(row[native ? 'thumbKey' : 'queueThumbKey']);
      if (!Remote._queueRevisionPattern.hasMatch(key)) continue;
      if (covers.lookup(_coverScope, key) == null) {
        missing = true;
        continue;
      }
      if (native) {
        covers.acceptPreview(_coverScope, key, '', slot: slot);
      }
      if (native || row['playable'] == true && row['browsable'] == false) {
        sample ??= key;
      }
    }
    final opened = _openingMangoPicture;
    if (mango && opened != null) {
      if (!missing || sample != null) _openingMangoPicture = null;
      if (sample != null &&
          run.fromBeginning &&
          page == 0 &&
          run.parent == opened.parent &&
          (native
              ? frame['parent'] == opened.parent
              : frame['title'] == opened.title &&
                    frame['mangoPlaylistSize'] is int)) {
        covers.acceptPreview(_coverScope, sample, '', slot: opened.slot);
      }
    }
    if (!missing) _browserPreviewFrame = run.frame;
    _trackCoverWrites();
  }

  // A numbered album page often contains only one image, in its header.
  // Use it for display only, never as a playlist song or playback identity.
  Uint8List? albumTrackPicture(Json row) {
    if (!_previews ||
        !_matchesCollection ||
        libraryInvalidated ||
        !assistedReady ||
        library['albumTracks'] != true ||
        library['scopeSource'] != Remote.appleMusic ||
        library['scopeEpoch'] != state['sourceEpoch'] ||
        row['playable'] != true ||
        row['browsable'] != false ||
        !_run!.ownsPictureRow(row)) {
      return null;
    }
    if (row.containsKey('thumbKey')) {
      return covers.lookup(_coverScope, textValue(row['thumbKey']));
    }
    // An album can also be opened from an artist. Trust its own header
    // regardless of navigation, but only borrow a parent from Albums.
    final header = textValue(_collectionCover?['headerKey']);
    if (header.isNotEmpty) return covers.lookup(_coverScope, header);
    if (_collectionCover?['section'] != 'Albums') return null;
    return _rowCover(
      _displayParent,
      textValue(_collectionCover?['thumbKey']),
      header: true,
    );
  }

  // Keep an illustrative playlist tile separate from both its real header
  // and each recording. It can never count as a successful provider repair.
  String _playlistPictureSlot(String parent, String name) {
    if (!Remote._queueRevisionPattern.hasMatch(parent) || name.trim().isEmpty) {
      return '';
    }
    return sha256
        .convert(
          utf8.encode(jsonEncode(['apple-playlist-picture-v1', parent, name])),
        )
        .toString();
  }

  bool _canIllustratePlaylist(Json row) {
    if (!_previews ||
        !assistedReady ||
        libraryInvalidated ||
        appleSection != 'Playlists' ||
        appleLayout != 'playlists' ||
        library['scopeSource'] != Remote.appleMusic ||
        library['scopeEpoch'] != state['sourceEpoch'] ||
        _run?.ownsPictureRow(row) != true ||
        row['browsable'] != true ||
        row['playable'] != false ||
        row.containsKey('thumbKey')) {
      return false;
    }
    // Names alone cannot distinguish two playlists at the same position
    // after a reorder. Do not learn or revive a representative for a tie.
    return _run!.uniquePictureKey(textValue(row['rowKey']));
  }

  Uint8List? playlistPicture(Json row) {
    if (!_canIllustratePlaylist(row)) return null;
    final parent = _previewSlot(row, displayOnly: true);
    return covers.lookup(
      _coverScope,
      '',
      slot: _playlistPictureSlot(parent, textValue(row['title'])),
    );
  }

  bool get _unillustratedPlaylist =>
      _previews &&
      _matchesCollection &&
      !libraryInvalidated &&
      assistedReady &&
      _collectionCover?['section'] == 'Playlists' &&
      _collectionCover?['allowRepresentative'] == true &&
      _collectionCover?['thumbKey'] == null &&
      _collectionCover?['headerKey'] == null &&
      library['scopeSource'] == Remote.appleMusic &&
      library['scopeEpoch'] == state['sourceEpoch'] &&
      library['albumTracks'] != true &&
      _run!.fromBeginning &&
      _displayParent.isNotEmpty;

  String _representativeKey(Iterable<Json> rows) {
    for (final row in rows) {
      final key = textValue(
        row[row.containsKey('thumbKey') || !_allowQueueHints
            ? 'thumbKey'
            : 'queueThumbKey'],
      );
      if (row['playable'] == true &&
          row['browsable'] == false &&
          _previewSlot(row, displayOnly: true).isNotEmpty &&
          Remote._queueRevisionPattern.hasMatch(key) &&
          covers.lookup(_coverScope, key) != null) {
        return key;
      }
    }
    return '';
  }

  Uint8List? get _openPlaylistPicture {
    if (!_unillustratedPlaylist) return null;
    final rows = _run!.rows.take(50);
    final key = _representativeKey(rows);
    if (key.isNotEmpty) return covers.lookup(_coverScope, key);
    if (rows.any(
      (row) => row.containsKey('thumbKey') || row.containsKey('queueThumbKey'),
    )) {
      return null;
    }
    return covers.lookup(
      _coverScope,
      '',
      slot: _playlistPictureSlot(_displayParent, textValue(library['title'])),
    );
  }

  void _rememberPlaylistPicture(List<Json> rows) {
    if (!_unillustratedPlaylist || page != 0 || _run!.canReturn) return;
    final key = _representativeKey(rows);
    final slot = _playlistPictureSlot(
      _displayParent,
      textValue(library['title']),
    );
    if (key.isEmpty || slot.isEmpty) return;
    covers.acceptPreview(_coverScope, key, '', slot: slot);
  }
}
