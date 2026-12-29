import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'cover_store.dart' show ArtworkStage;
import 'remote.dart';

/// One entry in the Apple Music library. The existing small repair actions
/// keep their original limits. Only this confirmation can start a full pass.
class ArtworkSyncControls extends StatelessWidget {
  const ArtworkSyncControls({
    super.key,
    required this.remote,
    required this.ios,
  });
  final Remote remote;
  final bool ios;

  Future<void> _confirm(BuildContext context, {int? skipPlaylist}) async {
    if (!remote.canSyncArtwork) return;
    final gesture = remote.artworkGesture;
    final paused = remote.artworkPaused;
    final skip = skipPlaylist != null;
    if (skip && remote.pausedArtworkPlaylist != skipPlaylist) return;
    if (remote.listLocation case final location?) {
      remote.pauseLibraryPaging(location);
    }
    FocusScope.of(context).unfocus();
    final answer = await showAdaptiveDialog<String>(
      context: context,
      builder: (context) {
        Widget option(String label) {
          void choose() => Navigator.pop(context, label);
          return ios
              ? CupertinoDialogAction(onPressed: choose, child: Text(label))
              : TextButton(onPressed: choose, child: Text(label));
        }

        return AlertDialog.adaptive(
          scrollable: true,
          title: Text(
            skip
                ? 'Skip playlist $skipPlaylist?'
                : paused
                ? 'Resume artwork sync?'
                : 'Sync all artwork?',
          ),
          content: Text(
            '${skip
                ? 'Keep its saved pictures and leave its rows out of the totals. Remote will check the playlist order before continuing.\n\n'
                : paused
                ? 'Saved pictures stay on this phone. An unfinished list may be checked again.\n\n'
                : ''}'
            'This can wake the player, scroll downloaded playlists, songs, albums and artists, '
            'and search within downloaded songs for missing covers. It won’t play music.\n\n'
            'Large libraries can take hours. Keep the app open and the player nearby. '
            'The phone screen stays on during sync.',
          ),
          actions: [
            option('Cancel'),
            if (paused && !skip) option('Start over'),
            option(
              skip
                  ? 'Skip and continue'
                  : paused
                  ? 'Resume'
                  : 'Sync',
            ),
          ],
        );
      },
    );
    if (!context.mounted ||
        answer == null ||
        answer == 'Cancel' ||
        gesture != remote.artworkGesture ||
        !remote.canSyncArtwork) {
      return;
    }
    await remote.syncArtwork(
      gesture,
      restart: answer == 'Start over',
      skipPlaylist: skipPlaylist,
    );
  }

  @override
  Widget build(BuildContext context) {
    final working = remote.syncingArtwork;
    if (!working && !remote.offersArtworkSync) return const SizedBox.shrink();
    final mark = remote.artworkProgress;
    final paused = remote.artworkPaused;
    final number = remote.pausedArtworkPlaylist;
    final theme = Theme.of(context).textTheme;
    final action = working
        ? remote.stopArtworkSync
        : remote.canSyncArtwork
        ? () => _confirm(context)
        : null;
    final label = working
        ? 'Stop'
        : paused
        ? 'Resume'
        : 'Sync all artwork';
    final button = working
        ? ios
              ? CupertinoButton.tinted(onPressed: action, child: Text(label))
              : FilledButton.tonal(onPressed: action, child: Text(label))
        : ios
        ? CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: action,
            child: Text(label),
          )
        : TextButton(onPressed: action, child: Text(label));

    final totals = mark == null
        ? ''
        : '${mark.total} checked · ${mark.gaps} missing'
              '${mark.skipped == 1
                  ? ' · 1 playlist skipped'
                  : mark.skipped > 1
                  ? ' · ${mark.skipped} playlists skipped'
                  : ''}';
    final reason = remote.artworkPauseReason;
    final capacity = remote.covers.nearCapacity
        ? 'Preview storage is full or nearly full. New pictures can replace older ones. Counts show what was found during the scan.'
        : '';
    if (working && mark != null) {
      final pictures = remote.recentArtwork;
      final found = mark.total - mark.gaps;
      final detail = SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Syncing artwork',
              style: theme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            _StageIndicator(mark.stage, ios: ios),
            const SizedBox(height: 24),
            SizedBox(
              height: 56,
              child: Center(
                child: pictures.isEmpty
                    ? const CircularProgressIndicator.adaptive()
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 8,
                          children: [
                            for (final picture in pictures)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(9),
                                child: Image.memory(
                                  picture,
                                  width: 56,
                                  height: 56,
                                  fit: BoxFit.cover,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox.shrink(),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              remote.artworkActivity,
              textAlign: TextAlign.center,
              style: theme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              found == 1 ? '1 row with artwork' : '$found rows with artwork',
              textAlign: TextAlign.center,
              style: theme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(totals, textAlign: TextAlign.center, style: theme.bodyMedium),
            const SizedBox(height: 12),
            Text(
              capacity.isEmpty
                  ? 'The same song can count in several lists. More covers may appear as pages are rechecked.'
                  : capacity,
              textAlign: TextAlign.center,
              style: theme.bodySmall,
            ),
            if (remote.artworkProgressTemporary) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  'Progress couldn’t be saved. Keep the app open.',
                  textAlign: TextAlign.center,
                  style: theme.bodyMedium,
                ),
              ),
            ],
          ],
        ),
      );
      // Keep Stop reachable and stationary even when page text wraps,
      // storage fails, or accessibility type makes the details scroll.
      return LayoutBuilder(
        builder: (context, bounds) {
          final stop = Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 144, minHeight: 48),
              child: button,
            ),
          );
          final fixed = bounds.hasBoundedHeight && bounds.maxHeight >= 144;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: fixed
                  ? Column(
                      children: [
                        Expanded(child: Center(child: detail)),
                        stop,
                      ],
                    )
                  : SingleChildScrollView(
                      child: Column(children: [stop, detail]),
                    ),
            ),
          );
        },
      );
    }

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (mark != null)
            Semantics(
              liveRegion: true,
              child: Text(
                '${paused ? (remote.libraryLoading ? 'Finishing this page…' : 'Artwork sync paused') : 'Artwork checked'}\n$totals'
                '${number == null ? '' : '\nPaused at playlist $number'}'
                '${reason.isNotEmpty ? '\n$reason' : ''}'
                '${capacity.isNotEmpty ? '\n$capacity' : ''}'
                '${remote.artworkProgressTemporary ? (paused ? '\nProgress couldn’t be saved. Resume before closing the app.' : '\nAn older progress marker may return after restart.') : ''}'
                '${remote.artworkTemporary ? '\nSome pictures couldn’t be saved.' : ''}',
                style: theme.bodyMedium,
              ),
            ),
          button,
          if (number != null && remote.canSyncArtwork)
            if (ios)
              CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => _confirm(context, skipPlaylist: number),
                child: Text('Skip playlist $number'),
              )
            else
              TextButton(
                onPressed: () => _confirm(context, skipPlaylist: number),
                child: Text('Skip playlist $number'),
              ),
        ],
      ),
    );
  }
}

class _StageIndicator extends StatelessWidget {
  const _StageIndicator(this.stage, {required this.ios});
  final ArtworkStage stage;
  final bool ios;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = ios
        ? CupertinoTheme.of(context).primaryColor
        : theme.colorScheme.primary;
    // A stage is a type of work, not a time estimate or a row percentage.
    final name = switch (stage) {
      ArtworkStage.playlists => 'Playlists',
      ArtworkStage.headers => 'Playlist covers',
      ArtworkStage.songs => 'All songs',
      ArtworkStage.tracks => 'Songs in playlists',
      ArtworkStage.albums => 'Albums',
      ArtworkStage.artists => 'Artists',
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Stage ${stage.index + 1} of ${ArtworkStage.values.length} · $name',
          style: theme.textTheme.labelLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: 240,
          child: Row(
            spacing: 5,
            children: [
              for (final step in ArtworkStage.values)
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: step.index <= stage.index
                          ? accent
                          : theme.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: SizedBox(height: step == stage ? 6 : 3),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
