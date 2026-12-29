import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'lyric_store.dart';
import 'local_media_dialog.dart';
import 'remote.dart';

/// Setup can manage the whole collection. A Lyrics miss can only import
/// or update it, bound to the same authorized recording and open reader.
Future<void> manageLyricCollection(
  BuildContext context,
  Remote remote, {
  required ValueChanged<String> message,
  Object? reader,
}) async {
  final store = remote.savedLyrics;
  final apple = Theme.of(context).platform == TargetPlatform.iOS;
  final route = ModalRoute.of(context);
  final target = remote.collectionTarget(reader);
  if (store == null || target == null) return;
  final id = LyricCollection.identity(target.player, target.source);
  if (id == null) return;
  final scope = '${remote.sourceName} · ${remote.savedPlayerName}';
  bool active() =>
      context.mounted &&
      route?.isActive == true &&
      remote.collectionTarget(reader) == target;
  Future<String?> ask(
    String title,
    String body,
    String confirm, {
    bool remove = false,
    String? alternative,
    String? changeOrder,
  }) async {
    if (!context.mounted || !active()) return null;
    final choice = await showLocalMediaDialog<String>(
      context: context,
      changes: remote,
      current: active,
      builder: (context) {
        Widget option(String label, {bool destructive = false}) {
          void choose() => Navigator.pop(context, label);
          return apple
              ? CupertinoDialogAction(
                  onPressed: choose,
                  isDestructiveAction: destructive,
                  child: Text(label),
                )
              : TextButton(onPressed: choose, child: Text(label));
        }

        return AlertDialog.adaptive(
          scrollable: true,
          title: Text(title),
          content: Text('$scope\n\n$body'),
          actions: [
            option(remove ? 'Keep' : 'Cancel'),
            if (alternative != null) option(alternative),
            if (changeOrder != null) option(changeOrder),
            option(confirm, destructive: remove),
          ],
        );
      },
    );
    return active() ? choice : null;
  }

  try {
    message('');
    final previous = await store.collectionCount(id);
    if (!active()) return;
    if (previous < 0 && reader != null) {
      message('Check this collection in Setup before adding new files.');
      return;
    }
    if (previous != 0 && reader == null) {
      final description = previous < 0
          ? 'This collection couldn’t be read.'
          : previous == 1
          ? '1 recording on this phone.'
          : '$previous recordings on this phone.';
      final first = previous > 0 && await store.collectionFirst(id);
      if (!active()) return;
      final order = first ? 'Phone collection first' : 'Player file first';
      final changeOrder = first ? 'Use player first' : 'Use phone first';
      final choice = await ask(
        'Offline collection',
        [
          description,
          if (previous > 0)
            '$order. Your saved choices come first. If both files exist, the phone copy can take priority only when the song, artist, album and duration match exactly.',
          'Removing the collection keeps individual saves and the original file.',
        ].join('\n\n'),
        'Remove collection',
        remove: true,
        alternative: previous > 0 ? 'Add or update' : null,
        changeOrder: previous > 0 ? changeOrder : null,
      );
      if (!active()) return;
      if (previous > 0 && choice == changeOrder) {
        final changed = await store.setCollectionFirst(
          id,
          !first,
          active: active,
        );
        if (!active()) return;
        final next = first ? 'Player file first' : 'Phone collection first';
        message(
          changed
              ? '$next for $scope. Individual saves still come first.'
              : 'Couldn’t change lyric priority. Check storage and try again.',
        );
        return;
      }
      if (choice == 'Remove collection') {
        final removed = await store.removeCollection(id);
        message(
          removed
              ? 'Collection removed for $scope. Your individual saves are unchanged.'
              : 'Couldn’t remove the collection. Check storage and try again.',
        );
        return;
      }
      if (choice != 'Add or update' || previous < 1) return;
    }
    if (await ask(
          previous == 0 ? 'Import timed lyrics?' : 'Check another file?',
          previous == 0
              ? 'Choose a local .dx340-lyrics.json file prepared from your LRC files. Remote checks the song, artist, album and duration. Up to 4,096 recordings and 8 MB.'
              : 'Choose a local .dx340-lyrics.json file. Review additions and changes before saving. Songs missing from the new file stay on this phone.',
          'Choose file',
        ) !=
        'Choose file') {
      return;
    }
    final bytes = reader != null
        ? await remote.pickReaderCollection(reader)
        : await _pickSetupCollection(remote);
    if (bytes == null || !context.mounted) return;
    if (!active()) {
      message('Player or source changed. Nothing imported.');
      return;
    }
    if (bytes is! Uint8List) throw const FormatException();
    message('Checking the collection on this phone…');
    final batch = await LyricCollection.prepare(
      bytes,
      target.player,
      target.source,
    );
    if (!active()) {
      message('Player or source changed. Nothing imported.');
      return;
    }
    if (batch == null || batch.count == 0) throw const FormatException();
    message('');
    final total = batch.count == 1
        ? '1 recording'
        : '${batch.count} recordings';
    final skipped = batch.skipped == 0
        ? ''
        : ' Skipped ${batch.skipped} incomplete, conflicting or duplicate entries.';
    if (previous > 0) {
      message('Comparing with the collection on this phone…');
      final review = await store.reviewCollection(batch);
      if (!active()) {
        message('Player or source changed. Nothing imported.');
        return;
      }
      if (review == null) {
        message('Couldn’t verify the current collection. Nothing changed.');
        return;
      }
      final add = review.added;
      final change = review.changed;
      if (add == 0 && change == 0) {
        message('No new or changed recordings.$skipped');
        return;
      }
      final keep = review.canApply(replaceChanged: false);
      final update = change > 0 && review.canApply(replaceChanged: true);
      if (!keep && !update) {
        message(
          'The combined collection exceeds 4,096 recordings or 8 MB. Choose a smaller set. Nothing changed.',
        );
        return;
      }
      message('');
      final revise = add == 0 ? 'Update changed' : 'Add and update';
      final decision = await ask(
        'Review lyrics',
        [
          '$add new · $change changed.$skipped',
          if (change > 0)
            'Updating replaces matching lyrics or search labels in this collection.',
          if (change > 0 && !update) 'Only new recordings fit within 8 MB.',
          if (add > 0 && !keep) 'Only the updated versions fit within 8 MB.',
          'Other recordings, individual saves and file priority stay the same.',
        ].join('\n\n'),
        update ? revise : 'Add new only',
        alternative: update && keep ? 'Add new only' : null,
      );
      if (decision != 'Add new only' && decision != revise) return;
      final replace = decision == revise;
      final saved = await store.updateCollection(
        review,
        replaceChanged: replace,
        active: active,
      );
      if (saved && reader != null) {
        await remote.reloadReaderCollection(reader);
      }
      final resulting = review.total == 1
          ? '1 recording'
          : '${review.total} recordings';
      message(
        saved
            ? '$resulting saved for $scope. Added $add. Updated ${replace ? change : 0}.$skipped'
            : 'Couldn’t update the collection. Check the connection and storage. Your previous files are unchanged.',
      );
      return;
    }
    if (await ask(
          'Save $total?',
          'Use these lyrics on this phone when a matching song has no saved copy or Music file.$skipped Artist names, album labels and lyrics stay on this phone for offline search. You can change which file opens first in Lyric collection.',
          'Save collection',
        ) !=
        'Save collection') {
      return;
    }
    message('Saving on this phone…');
    final saved = await store.installCollection(
      batch,
      includeArtists: true,
      active: active,
    );
    if (saved && reader != null) {
      await remote.reloadReaderCollection(reader);
    }
    message(
      saved
          ? '$total saved for $scope.$skipped'
          : 'Couldn’t save the collection. Check storage and try again.',
    );
  } catch (_) {
    message(
      'No collection imported. Choose a local .dx340-lyrics.json file with timed lyrics up to 8 MB.',
    );
  }
}

Future<Object?> _pickSetupCollection(Remote remote) async {
  final bytes = await remote.bridge.call('pickLyricsCollection');
  if (bytes == null) return null;
  // Android Files can deliver a result just before onResume.
  if (remote.lyricReaderHidden) {
    final resumed = Completer<void>();
    void changed() {
      if (!remote.lyricReaderHidden && !resumed.isCompleted) {
        resumed.complete();
      }
    }

    final controller = remote;
    controller.addListener(changed);
    try {
      await resumed.future.timeout(const Duration(seconds: 15));
    } finally {
      controller.removeListener(changed);
    }
  }
  return bytes;
}
