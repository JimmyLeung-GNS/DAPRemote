import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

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

  Future<void> _confirm(BuildContext context) async {
    if (!remote.canSyncArtwork) return;
    final gesture = remote.artworkGesture;
    final paused = remote.artworkPaused;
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
          title: Text(paused ? 'Resume artwork sync?' : 'Sync all artwork?'),
          content: Text(
            '${paused ? 'Saved pictures stay on this phone. An unfinished list may be checked again.\n\n' : ''}'
            'This can wake the player, scroll downloaded playlists, songs, albums and artists, '
            'and search within downloaded songs for missing covers. It won’t play music.\n\n'
            'Large libraries can take hours. Keep the app open and the player nearby. '
            'The phone screen stays on during sync.',
          ),
          actions: [
            option('Cancel'),
            if (paused) option('Start over'),
            option(paused ? 'Resume' : 'Sync'),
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
    await remote.syncArtwork(gesture, restart: answer == 'Start over');
  }

  @override
  Widget build(BuildContext context) {
    final working = remote.syncingArtwork;
    if (!working && !remote.offersArtworkSync) return const SizedBox.shrink();
    final mark = remote.artworkProgress;
    final paused = remote.artworkPaused;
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
    final button = ios
        ? CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: action,
            child: Text(label),
          )
        : TextButton(onPressed: action, child: Text(label));

    final totals = mark == null
        ? ''
        : '${mark.total} checked · ${mark.gaps} missing'
              '${mark.skipped > 0 ? ' · ${mark.skipped} playlists skipped' : ''}';
    final reason = remote.artworkPauseReason;
    if (working) {
      final pictures = remote.recentArtwork;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Syncing artwork',
                style: theme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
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
                totals,
                textAlign: TextAlign.center,
                style: theme.bodyMedium,
              ),
              const SizedBox(height: 12),
              button,
            ],
          ),
        ),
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
                '${reason.isNotEmpty ? '\n$reason' : ''}'
                '${remote.artworkTemporary ? '\nSome pictures couldn’t be saved.' : ''}',
                style: theme.bodyMedium,
              ),
            ),
          button,
        ],
      ),
    );
  }
}
