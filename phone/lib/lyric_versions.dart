import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'lyric_store.dart';
import 'lyrics.dart' show recordingLength;
import 'remote.dart';

/// A suggestion from the current tags, never a path returned by the player.
class MusicLyricPlacement extends StatelessWidget {
  const MusicLyricPlacement(this.remote, {super.key});
  final Remote remote;

  // Guidance only. No file access, path or song details leave the phone.
  // Only show a destination that works on both the player and Windows.
  String? get _placement {
    if (remote.state['source'] == Remote.mango) {
      return 'In the player’s Music folder, put the .lrc beside the FLAC or WAV. Keep the full filename, including the track number, and change only the extension.';
    }
    if (remote.state['source'] != Remote.appleMusic) return null;
    final song = remote.lyricSong;
    final parts = [song.artist, song.album, '${song.title}.lrc'];
    final reserved = RegExp(
      r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
      caseSensitive: false,
    );
    if (!song.searchable ||
        song.title.trim() != song.title ||
        parts.any(
          (s) =>
              s.isEmpty ||
              s.trim() != s ||
              s.startsWith('.') ||
              s.endsWith('.') ||
              reserved.hasMatch(s) ||
              utf8.encode(s).length > 255 ||
              RegExp(
                r'[<>:"/\\|?*\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]',
              ).hasMatch(s),
        )) {
      return null;
    }
    return 'If you have a timed file for this version, put it in the player’s shared Music folder. With no matching local recording, use this exact name.\n\nMusic/${parts.join('/')}';
  }

  @override
  Widget build(BuildContext context) {
    final hint = _placement;
    if (hint == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Text(
        hint,
        style: const TextStyle(
          color: Color(0xffbaeaff),
          fontSize: 15,
          height: 1.4,
        ),
      ),
    );
  }
}

/// One tap lists recordings. A second tap explicitly requests one .lrc.
/// Leaving this panel cancels its read without closing the song reader.
class LyricVersionsOnPlayer extends StatefulWidget {
  const LyricVersionsOnPlayer({
    super.key,
    required this.remote,
    required this.session,
    required this.rememberChoice,
    required this.onSelect,
    required this.onAdd,
  });
  final Remote remote;
  final Object session;
  final bool rememberChoice;
  final ValueChanged<SavedLyrics> onSelect;
  final VoidCallback onAdd;

  @override
  State<LyricVersionsOnPlayer> createState() => _VersionsOnPlayerState();
}

class _VersionsOnPlayerState extends State<LyricVersionsOnPlayer> {
  final _scroll = ScrollController();
  MusicLyricPage? _page;
  String? _message;
  Object? _ticket;
  MusicLyricChoice? _opening;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    final ticket = _ticket;
    if (ticket != null) widget.remote.cancelMusicVersions(ticket);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load([MusicLyricChoice? choice]) async {
    final r = widget.remote;
    if (_ticket != null || r.lyricSession != widget.session) return;
    final ticket = Object();
    setState(() {
      _ticket = ticket;
      _opening = choice;
      _message = null;
      if (choice == null) _page = null;
    });
    final page = choice == null
        ? await r.listMusicVersions(widget.session, ticket)
        : _page;
    final version = choice == null
        ? null
        : await r.openMusicVersion(widget.session, ticket, choice);
    if (!mounted || r.lyricSession != widget.session || _ticket != ticket) {
      return;
    }
    setState(() {
      _ticket = null;
      _opening = null;
      _page = page;
      if (page == null) {
        _message = 'Couldn’t check Music. Try again when the player is ready.';
      } else if (choice != null && version == null) {
        _message =
            'Couldn’t open this file. Try a different recording or reload the list.';
      }
    });
    if (version != null) {
      widget.onSelect(version);
    } else if (_message != null && _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    final choices = page?.choices ?? const <MusicLyricChoice>[];
    final song = widget.remote.lyricSong;
    final busy = _ticket != null;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const Text(
          'Find in Music',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 25),
        ),
        const SizedBox(height: 8),
        if (song.album.isNotEmpty)
          Text(
            'Current album · ${song.album}',
            style: const TextStyle(fontSize: 16, color: Color(0xffbaeaff)),
          ),
        if (choices.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            widget.rememberChoice
                ? 'Your choice is saved offline for this recording on this phone.'
                : 'Choose lyrics for this recording. Playback stays the same.',
            style: const TextStyle(color: Colors.white70, fontSize: 16),
          ),
        ],
        const SizedBox(height: 18),
        if (busy && _opening == null) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 16),
          const Text('Checking this artist’s folders…'),
        ],
        if (_message != null)
          Semantics(liveRegion: true, child: Text(_message!)),
        if (page != null && choices.isEmpty && !busy) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              page.limited
                  ? 'The search stopped early. No match in the folders checked.'
                  : 'No matching .lrc file in this artist’s folders.',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Add a timed .lrc file from this phone for synced lyrics. '
            'Keep Lyrics open to follow the next song.',
            style: TextStyle(color: Colors.white70, fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: widget.onAdd,
              icon: const Icon(CupertinoIcons.doc_text),
              label: const Text('Add from phone'),
            ),
          ),
        ],
        if (choices.isNotEmpty && page?.limited == true)
          const Text(
            'Only part of this artist’s library was checked.',
            style: TextStyle(color: Colors.white70),
          ),
        if (_message != null ||
            (!busy && (choices.isEmpty || page?.limited == true)))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : () => _load(),
              icon: const Icon(CupertinoIcons.refresh),
              label: const Text('Reload list'),
            ),
          ),
        if (page != null && !page.limited && choices.isEmpty && !busy)
          MusicLyricPlacement(widget.remote),
        for (final choice in choices) ...[
          const Divider(height: 1, color: Colors.white12),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              vertical: 5,
              horizontal: 1,
            ),
            title: Text(
              choice.album,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              [
                if (choice.disc.isNotEmpty) choice.disc,
                choice.name,
              ].join(' · '),
            ),
            trailing: choice == _opening
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    CupertinoIcons.doc_text,
                    color: Colors.white70,
                    size: 21,
                  ),
            onTap: busy ? null : () => _load(choice),
          ),
        ],
      ],
    );
  }
}

/// Reading the second copy is deferred until the listener opens this
/// view. Rebuilds from the playback clock must never start another read.
class ComparePhoneLyrics extends StatelessWidget {
  const ComparePhoneLyrics({
    super.key,
    required this.original,
    required this.offset,
    required this.saved,
    required this.lookup,
    required this.onSelect,
  });

  final SavedLyrics original;
  final int offset;
  final bool saved;
  final Future<SavedLyrics?> lookup;
  final ValueChanged<SavedLyrics> onSelect;

  String _summary(SavedLyrics copy) {
    final doc = copy.document;
    final lines = doc.lines.where((line) => line.text.trim().isNotEmpty);
    final count = lines.length;
    final translated = lines
        .where((line) => line.translation.isNotEmpty)
        .length;
    final offset = identical(copy, original) ? this.offset : copy.offsetMs;
    return [
      '$count ${doc.timed ? 'timed' : 'plain'} ${count == 1 ? 'line' : 'lines'}',
      if (translated > 0) '$translated with a second line',
      if (lines.any((line) => line.words.isNotEmpty)) 'Word timing',
      if (doc.timed && lines.isNotEmpty)
        'Last line at ${recordingLength(lines.last.atMs!)}',
      if (offset != 0) 'Offset ${offset > 0 ? '+' : ''}$offset ms',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<SavedLyrics?>(
    future: lookup,
    builder: (context, snapshot) {
      final other = snapshot.data;
      final waiting = snapshot.connectionState != ConnectionState.done;
      final same =
          other != null &&
          other.offsetMs == offset &&
          jsonEncode(other.document.toList()) ==
              jsonEncode(original.document.toList());
      const heading = TextStyle(fontSize: 18, fontWeight: FontWeight.w600);
      const detail = TextStyle(color: Colors.white70, height: 1.45);
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          const Text(
            'Compare lyrics',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 22),
          Text(saved ? 'Saved on this phone' : 'Music folder', style: heading),
          Text(_summary(original), style: detail),
          const Divider(height: 34, color: Colors.white24),
          const Text('Phone collection', style: heading),
          if (waiting)
            const Text('Checking this recording…', style: detail)
          else if (other == null) ...[
            const Text('No exact match in this collection.'),
            const Text(
              'Check the title, artist, album and track length in the file you imported.',
              style: detail,
            ),
          ] else if (same)
            const Text('Both copies have the same words and timing.')
          else ...[
            Text(_summary(other), style: detail),
            const SizedBox(height: 22),
            FilledButton(
              onPressed: () => onSelect(other),
              child: const Text('Preview phone lyrics'),
            ),
            const SizedBox(height: 10),
            const Text(
              'Use Original to switch back. Saving changes only this song on this phone.',
              style: detail,
            ),
          ],
        ],
      );
    },
  );
}

/// This panel reads only a phone collection. Entering an alternate name
/// never changes the player's metadata. A deliberate tap previews the words.
class LyricEditionsOnPhone extends StatefulWidget {
  const LyricEditionsOnPhone({
    super.key,
    required this.remote,
    required this.session,
    required this.onSelect,
  });
  final Remote remote;
  final Object session;
  final ValueChanged<SavedLyrics> onSelect;

  @override
  State<LyricEditionsOnPhone> createState() => _EditionsState();
}

class _EditionsState extends State<LyricEditionsOnPhone> {
  CollectionEdition? _loading;
  CollectionEdition? _unavailable;

  late final _title = TextEditingController(
    text: widget.remote.lyricSong.title,
  );
  late final _artist = TextEditingController(
    text: widget.remote.lyricSong.artist,
  );
  late bool _editing = widget.remote.otherEditions.isEmpty;
  List<CollectionEdition>? _found;
  bool _searching = false;
  bool _byTitle = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    // Only the explicit review actions can ask to list other artists.
    // Never open a lyric or start a new search on an ordinary rebuild.
    if (widget.remote.hasTitleMatches || widget.remote.hasCaseMatches) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.remote.lyricSession == widget.session) {
          _search(
            titleOnly: true,
            checkCaseVariants: widget.remote.hasCaseMatches,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    widget.remote.cancelCollectionSearch(widget.session);
    _title.dispose();
    _artist.dispose();
    super.dispose();
  }

  Future<void> _search({
    bool titleOnly = false,
    bool checkCaseVariants = false,
  }) async {
    if (_searching || !_editing) return;
    FocusScope.of(context).unfocus();
    final remote = widget.remote;
    final title = _title.text.trim();
    final artist = _artist.text.trim();
    if (title.isEmpty || (!titleOnly && artist.isEmpty)) {
      setState(
        () => _message = titleOnly
            ? 'Enter the title from your files.'
            : 'Enter the title and artist from your files.',
      );
      return;
    }
    setState(() {
      _searching = true;
      _message = null;
      _unavailable = null;
    });
    final versions = await remote.searchCollection(
      widget.session,
      title,
      artist,
      titleOnly: titleOnly,
      checkCaseVariants: checkCaseVariants,
    );
    if (!mounted || widget.session != remote.lyricSession) return;
    setState(() {
      _searching = false;
      if (versions == null) {
        _message =
            'Couldn’t read the collection. Check the names and try again.';
      } else if (versions.isEmpty) {
        _message = titleOnly
            ? 'No match in this collection. Check the title in your files.'
            : 'No match in this collection. Check the spelling of both names.';
      } else {
        _editing = false;
        _found = versions;
        _byTitle = titleOnly;
      }
    });
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    bool last = false,
  }) => TextField(
    key: ValueKey(label),
    controller: controller,
    readOnly: _searching,
    enableSuggestions: false,
    autocorrect: false,
    enableIMEPersonalizedLearning: false,
    smartDashesType: SmartDashesType.disabled,
    smartQuotesType: SmartQuotesType.disabled,
    maxLength: 512,
    textInputAction: last ? TextInputAction.search : TextInputAction.next,
    onSubmitted: last ? (_) => _search() : null,
    onChanged: (_) {
      if (_message != null) setState(() => _message = null);
    },
    cursorColor: Colors.white,
    style: const TextStyle(color: Colors.white),
    decoration: InputDecoration(
      labelText: label,
      counterText: '',
      filled: true,
      fillColor: Colors.white10,
      labelStyle: const TextStyle(color: Colors.white70),
      border: OutlineInputBorder(
        borderSide: BorderSide.none,
        borderRadius: BorderRadius.circular(14),
      ),
    ),
  );

  Future<void> _open(CollectionEdition item) async {
    final r = widget.remote;
    if (_loading != null || r.lyricSession != widget.session) return;
    setState(() {
      _loading = item;
      _unavailable = null;
    });
    final lyrics = await r.previewEdition(widget.session, item);
    if (!mounted || r.lyricSession != widget.session) return;
    if (lyrics == null) {
      setState(() {
        _loading = null;
        _unavailable = item;
      });
      return;
    }
    widget.onSelect(lyrics);
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.remote.lyricSong;
    final versions = _found ?? widget.remote.otherEditions;
    if (_editing) {
      return ListView(
        key: const ValueKey('collection-form'),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        children: [
          const Text(
            'Search offline collection',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 25),
          ),
          const SizedBox(height: 10),
          const Text(
            'Search this phone using the spelling in your files. A title-only search also checks common capitalizations.',
            style: TextStyle(color: Colors.white70, height: 1.4, fontSize: 16),
          ),
          const SizedBox(height: 20),
          _field('Title in file', _title),
          const SizedBox(height: 12),
          _field('Artist in file', _artist, last: true),
          const SizedBox(height: 16),
          if (_message != null)
            Semantics(liveRegion: true, child: Text(_message!)),
          if (_searching) const LinearProgressIndicator(),
          FilledButton.icon(
            onPressed: _searching ? null : _search,
            icon: const Icon(CupertinoIcons.search),
            label: const Text('Search this phone'),
          ),
          if (widget.remote.canSearchCollectionByTitle)
            TextButton(
              onPressed: _searching
                  ? null
                  : () => _search(titleOnly: true, checkCaseVariants: true),
              child: const Text('Search by title only'),
            ),
          if (widget.remote.otherEditions.isNotEmpty)
            TextButton(
              onPressed: _searching
                  ? null
                  : () {
                      widget.remote.cancelCollectionSearch(widget.session);
                      setState(() {
                        _found = null;
                        _byTitle = false;
                        _editing = false;
                        _message = null;
                      });
                    },
              child: const Text('Show original results'),
            ),
        ],
      );
    }
    return ListView(
      key: const ValueKey('collection-editions'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        const Text(
          'Other recordings',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 25),
        ),
        const SizedBox(height: 12),
        Text(
          'On player · ${song.album} · ${recordingLength(song.durationMs)}',
          style: const TextStyle(color: Color(0xffbaeaff), fontSize: 16),
        ),
        const SizedBox(height: 12),
        Text(
          _byTitle
              ? 'Check the artist, album and timing. Tap to preview lyrics. Save only if they match. Playback stays the same.'
              : 'Tap an album to preview its lyrics. The words or timing may differ. Save only if they match the song. Playback stays the same.',
          style: const TextStyle(
            color: Colors.white70,
            height: 1.4,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 16),
        if (_found != null && !_byTitle)
          Text(
            '${versions.first.title} · ${versions.first.artist}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _loading != null
                ? null
                : () => setState(() {
                    _editing = true;
                    _message = null;
                  }),
            icon: const Icon(CupertinoIcons.search),
            label: const Text('Change title or artist'),
          ),
        ),
        for (final item in versions) ...[
          const Divider(height: 1, color: Colors.white12),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              vertical: 5,
              horizontal: 1,
            ),
            title: Text(
              item.album,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              item == _unavailable
                  ? 'This file is no longer available.'
                  : _byTitle
                  ? '${item.title} · ${item.artist} · ${recordingLength(item.durationMs)}'
                  : recordingLength(item.durationMs),
            ),
            trailing: item == _loading
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    CupertinoIcons.doc_text,
                    color: Colors.white70,
                    size: 21,
                  ),
            onTap: _loading == null ? () => _open(item) : null,
          ),
        ],
      ],
    );
  }
}
