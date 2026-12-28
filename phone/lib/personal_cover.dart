part of 'remote.dart';

/// This token is never sent to a player. A file picker can hide the remote,
/// replace its Bluetooth link or leave the user on a different page.
class PersonalCoverTarget {
  PersonalCoverTarget._(
    this._id,
    this._row,
    this.title,
    this.artist,
    this._binding,
    this.current, {
    required this.isFolder,
    required this.forSongs,
    required this.inherited,
    required Uint8List? provider,
    this.playingImage,
    this.queueIndex,
    this.player = false,
  }) : _provider = provider;
  final Uint8List? _provider;
  bool get coveredFolder => isFolder && _provider != null;
  final Uint8List? playingImage;
  final int? queueIndex;
  final bool player;
  final String _id;
  final Json _row;
  final Object _binding;
  Object get gesture => (_id, _binding);
  final String title;
  final String artist;
  final Uint8List? current;
  final bool isFolder;
  final bool forSongs;
  final bool inherited;
}

extension PersonalCover on Remote {
  String? _personalCoverID(Json row) {
    final run = _run;
    if (run == null ||
        run.expired ||
        !authorized ||
        !can('canBrowse') ||
        libraryInvalidated ||
        run.scope != scope ||
        waitingForFolder ||
        row.containsKey('thumbKey') ||
        !run.rows.contains(row) ||
        textValue(row['title']).trim().isEmpty) {
      return null;
    }
    final String slot;
    if (musicPage) {
      slot = row['browsable'] == true ? _folderSlot(row) : _musicFileSlot(row);
    } else {
      if (!_previews ||
          !run.assisted ||
          library['scopeSource'] != Remote.appleMusic ||
          library['scopeEpoch'] != state['sourceEpoch'] ||
          textValue(state['sourceEpoch']).isEmpty ||
          songQuery.isNotEmpty ||
          library['albumTracks'] == true) {
        return null;
      }
      slot = _previewSlot(row, displayOnly: true);
    }
    if (!Remote._queueRevisionPattern.hasMatch(slot)) return null;
    String idFor(String slot) => sha256
        .convert(
          utf8.encode(
            jsonEncode([
              'personal-cover-v1',
              _coverScope,
              state['source'],
              slot,
              row['title'],
              if (!musicPage) row['subtitle'],
              row['browsable'],
              row['playable'],
            ]),
          ),
        )
        .toString();
    final primary = idFor(slot);
    if (musicPage ||
        covers.personalCount == 0 ||
        covers.personal(primary) != null) {
      return primary;
    }
    // A personal file can predate the first numbered view. Reuse the
    // original ID for display, edits and removal only while the entire
    // ordered view still proves it. Do not copy it to a numbered row.
    String? saved(String? previous) {
      if (previous == null ||
          previous == slot ||
          !Remote._queueRevisionPattern.hasMatch(previous)) {
        return null;
      }
      final id = idFor(previous);
      return covers.personal(id) == null ? null : id;
    }

    final page = saved(_previewPages?.slot(run, row, previousFor: slot));
    final playlist = saved(_earlierPlaylistSlot(row));
    if (page != null && playlist != null && page != playlist) return null;
    return page ?? playlist ?? primary;
  }

  Object get _personalBinding => (
    _connectionGesture,
    _personalGrant,
    scope,
    _coverScope,
    listLocation,
    _tab,
  );
  // A picture borrowed from the current player is transient. Only a
  // deliberate save in the same view can create a personal thumbnail.
  Object? _playingPictureBinding(Uint8List? image) => image == null
      ? null
      : (
          state['title'],
          state['artist'],
          state['album'],
          state['duration'],
          state['artworkKey'],
          lyricsKey,
          state['appleQueueItem'],
          state['mangoTrackKey'],
        );

  bool get _playerPictureAllowed =>
      (state['source'] == Remote.appleMusic && can('canReadCovers') ||
          state['source'] == Remote.mango && can('canReadMusicCovers')) &&
      {2, 3}.contains(state['playbackState']);

  // Retire an outstanding approval even if the previous track comes back
  // while Files is open. A new position or a pause is still the same song.
  Object get _playerPictureBinding => (
    _playerPictureAllowed,
    state['artworkKey'],
    _coverScope,
    scope,
    state['title'],
    state['artist'],
    state['album'],
    state['duration'],
    state['lyricsClockKey'],
    _playerPictureFile,
    state['appleQueueItem'],
    state['mangoTrackKey'],
    state['mangoQueuePosition'],
  );

  // A paused session may identify the recording without reporting a usable
  // position. An independently verified Music binding can anchor a local
  // picture in that case. Never rescue a malformed clock or use a panel key.
  String get _playerPictureFile =>
      state['lyricsClockKey'] == null ? _musicFileKey : '';

  String? get _playerPictureId {
    if (_disposed ||
        !_foreground ||
        !_playerPictureAllowed ||
        state['artworkKey'] != null && _playbackArt == null ||
        textValue(state['sourceEpoch']).isEmpty ||
        (!Remote._queueRevisionPattern.hasMatch(lyricClockKey) &&
            _playerPictureFile.isEmpty) ||
        lyricSong.title.trim() == 'No active track' ||
        lyricSong.album.trim().isEmpty ||
        lyricSong.durationMs < 1000) {
      return null;
    }
    final index = _livePictureRow;
    if (_playbackArt == null &&
        index != null &&
        (queue[index].containsKey('thumbKey') ||
            queue[index].containsKey('thumb'))) {
      return null;
    }
    // Use the complete, exact metadata only. Never a rounded Apple duration,
    // a queue slot or a title-only match. No song label is written to disk.
    final key = _exactLyricKey;
    if (key == null) return null;
    return sha256.convert(utf8.encode('personal-player-v1:$key')).toString();
  }

  Uint8List? get _personalPlayerPicture {
    if (covers.personalCount == 0) return null;
    final id = _playerPictureId;
    return id == null ? null : covers.personal(id);
  }

  PersonalCoverTarget? get playerCover {
    if (_tab != 0 || busy) return null;
    final provider = _providerArtwork;
    // Only full verified bytes, never a borrowed album or queue thumbnail.
    if (provider != null && !identical(provider, _playbackArt)) return null;
    final id = _playerPictureId;
    if (id == null) return null;
    final song = lyricSong;
    return PersonalCoverTarget._(
      id,
      const {},
      song.title,
      '${song.artist} · ${song.album} · ${recordingLength(song.durationMs)}',
      (_connectionGesture, _playerPictureGrant, _playerPictureBinding),
      covers.personal(id),
      isFolder: false,
      forSongs: false,
      inherited: false,
      player: true,
      provider: provider,
      playingImage: provider,
    );
  }

  // The queue identity is separate from a Library browse, even if the
  // song labels are identical. Never use an image to establish a live ID.
  ({Uint8List? image, PersonalCoverTarget? target}) queueArtwork(
    int index,
    Json row, {
    required bool editable,
  }) {
    if (index < 0 || index >= queue.length || !identical(row, queue[index])) {
      return (image: null, target: null);
    }
    final apple = state['source'] == Remote.appleMusic;
    final current = apple ? isCurrentAppleRow(index) : isCurrentMangoRow(index);
    final picture = current ? _providerArtwork : null;
    final provider = queueCover(index, row);
    final visible = picture ?? provider;
    if (!_queuePreviews ||
        !authorized ||
        queueLoading ||
        queueChanged ||
        !_validQueuePage ||
        !Remote._queueRevisionPattern.hasMatch(queueRevision) ||
        row.containsKey('thumbKey') ||
        row.containsKey('thumb') ||
        _queueIndex[row['id']] != index ||
        provider != null ||
        !canSelectQueueRow(index) ||
        (!apple &&
            !Remote._queueOutputPattern.hasMatch(
              textValue(row['mangoTrackKey']),
            ))) {
      return (image: visible, target: null);
    }
    final canEdit =
        editable &&
        _foreground &&
        !_disposed &&
        _tab == 2 &&
        !busy &&
        !readingQueueNames &&
        !updatingQueue &&
        !searchingQueue;
    if (!canEdit && covers.personalCount == 0) {
      return (image: visible, target: null);
    }
    final slot = _queueCoverSlot(queueOffset + index, row);
    if (slot.isEmpty) return (image: visible, target: null);
    final id = sha256
        .convert(
          utf8.encode(jsonEncode(['personal-queue-v1', _coverScope, slot])),
        )
        .toString();
    final own = covers.personal(id);
    final live = current && identical(picture, _playbackArt) ? picture : null;
    final result = visible ?? own;
    if (!canEdit || (visible != null && live == null)) {
      return (image: result, target: null);
    }
    return (
      image: result,
      target: PersonalCoverTarget._(
        id,
        row,
        textValue(row['title']),
        'Track ${queueOffset + index + 1}',
        (
          _connectionGesture,
          _queueGesture,
          scope,
          _coverScope,
          _tab,
          _playingPictureBinding(live),
        ),
        own,
        isFolder: false,
        forSongs: false,
        inherited: false,
        provider: live,
        playingImage: live,
        queueIndex: index,
      ),
    );
  }

  PersonalCoverTarget? personalTarget(Json row) =>
      libraryArtwork(row, editable: true).target;

  // Scrolling can rebuild many items per frame. Resolve each row once,
  // using the same provider result for the preview and long press.
  ({Uint8List? image, PersonalCoverTarget? target}) libraryArtwork(
    Json row, {
    required bool editable,
  }) {
    final source = _providerThumbnail(row);
    // Once the player fills a folder tile, an existing personal choice
    // may still supply missing songs. Let the owner manage or remove it
    // without overriding the source picture on the folder itself.
    final folder = musicPage && row['browsable'] == true;
    final playing =
        editable &&
        source != null &&
        !musicPage &&
        identical(row, _playingRow) &&
        identical(source, _playbackArt) &&
        _playingKey == lyricsKey &&
        _playingArtKey == state['artworkKey'] &&
        _playingAlbum == state['album'] &&
        _matchesPlaying(row) &&
        _matchesUnillustratedRow(row);
    if (source != null &&
        !playing &&
        (!folder || !editable || covers.personalCount == 0)) {
      return (image: source, target: null);
    }
    final canEdit =
        editable &&
        _foreground &&
        !_disposed &&
        _tab == 1 &&
        canNavigateLibrary &&
        !findingCovers &&
        !savingSection;
    if (!canEdit && covers.personalCount == 0) {
      return (image: source, target: null);
    }
    final id = _personalCoverID(row);
    if (id == null) return (image: source, target: null);
    final own = covers.personal(id);
    if (source != null && own == null && !playing) {
      return (image: source, target: null);
    }
    // Only an explicitly opted-in, verified immediate Music folder can
    // supply the missing image. Never pass it down another directory or
    // use it for a live reference, a queue, a playlist or Now Playing.
    final parent =
        own == null &&
            musicPage &&
            row['playable'] == true &&
            covers.personalCount > 0
        ? _folderTrail[_run!.continuation]?.personal
        : null;
    final shared = parent != null && covers.personalForSongs(parent)
        ? covers.personal(parent)
        : null;
    final image = source ?? own ?? shared;
    if (!canEdit) return (image: image, target: null);
    final target = PersonalCoverTarget._(
      id,
      row,
      textValue(row['title']),
      musicPage ? '' : textValue(row['subtitle']),
      (_personalBinding, _playingPictureBinding(playing ? source : null)),
      own,
      isFolder: folder,
      forSongs: folder && covers.personalForSongs(id),
      inherited: shared != null,
      provider: source,
      playingImage: playing ? source : null,
    );
    return (image: image, target: target);
  }

  bool _matchesUnillustratedRow(Json row) =>
      !row.containsKey('thumbKey') &&
      !row.containsKey('thumb') &&
      _providerThumbnail(row, allowPlayback: false) == null;

  bool acceptsPersonalCover(PersonalCoverTarget target) {
    if (_disposed || !_foreground) return false;
    final index = target.queueIndex;
    final fresh = target.player
        ? playerCover
        : index == null
        ? personalTarget(target._row)
        : index >= queue.length
        ? null
        : queueArtwork(index, queue[index], editable: true).target;
    return fresh != null &&
        fresh._id == target._id &&
        fresh._binding == target._binding &&
        identical(fresh._provider, target._provider) &&
        identical(fresh.current, target.current) &&
        fresh.forSongs == target.forSongs;
  }

  Future<bool> setPersonalCover(
    PersonalCoverTarget target,
    Uint8List? image, {
    bool forSongs = false,
  }) async {
    bool current() => acceptsPersonalCover(target);
    if (!current() || forSongs && (!target.isFolder || image == null)) {
      return false;
    }
    final saved = await covers.setPersonal(
      target._id,
      image,
      current,
      forSongs: forSongs,
    );
    if (saved && !_disposed) {
      _lastClear = null;
      _notifyCoverResult();
    }
    return saved;
  }
}
