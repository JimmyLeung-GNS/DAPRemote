import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'cover_store.dart';
import 'local_media_dialog.dart';
import 'remote.dart';

/// Only the 96-pixel preview is written. Keep metadata and the original
/// picture outside the library and leave the system file provider untouched.
Future<Uint8List?> preparePersonalCover(Uint8List bytes) async {
  if (bytes.length < 24 || bytes.length > 8 * 1024 * 1024) return null;
  final head = ByteData.sublistView(bytes);
  final jpeg = head.getUint16(0) == 0xffd8 && bytes[2] == 0xff;
  final png =
      head.getUint32(0) == 0x89504e47 && head.getUint32(4) == 0x0d0a1a0a;
  if (!jpeg && !png) return null;
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? description;
  ui.Codec? decoder;
  ui.Image? decoded, small;
  ui.Picture? picture;
  try {
    description = await ui.ImageDescriptor.encoded(buffer);
    final size = Size(
      description.width.toDouble(),
      description.height.toDouble(),
    );
    if (size.shortestSide < 8 ||
        size.longestSide > 8192 ||
        size.longestSide > size.shortestSide * 4 ||
        size.width * size.height > 24000000) {
      return null;
    }
    decoder = await description.instantiateCodec(
      targetWidth: size.width <= size.height ? 128 : null,
      targetHeight: size.height < size.width ? 128 : null,
    );
    if (decoder.frameCount != 1) return null;
    decoded = (await decoder.getNextFrame()).image;
    final w = decoded.width.toDouble();
    final h = decoded.height.toDouble();
    final edge = w < h ? w : h;
    final canvas = ui.PictureRecorder();
    Canvas(canvas).drawImageRect(
      decoded,
      Rect.fromLTWH((w - edge) / 2, (h - edge) / 2, edge, edge),
      const Rect.fromLTWH(0, 0, 96, 96),
      Paint()..filterQuality = FilterQuality.medium,
    );
    picture = canvas.endRecording();
    small = await picture.toImage(96, 96);
    final image = await small.toByteData(format: ui.ImageByteFormat.png);
    return image == null ? null : Uint8List.sublistView(image);
  } catch (_) {
    return null;
  } finally {
    small?.dispose();
    picture?.dispose();
    decoded?.dispose();
    decoder?.dispose();
    description?.dispose();
    buffer.dispose();
  }
}

enum _Action { choose, use, remove, apply, playing, search }

/// Called after an intentional hold on a blank, personal or now playing tile.
/// Personal files stay local. Only an explicit Search downloads choice
/// sends a browse request for a blank, uniquely identified Songs row.
Future<void> chooseCover(
  BuildContext context,
  Remote remote,
  PersonalCoverTarget target,
) async {
  final ios = Theme.of(context).platform == TargetPlatform.iOS;
  bool current() => context.mounted && remote.acceptsPersonalCover(target);
  if (!current()) return;
  void notice(String message) {
    if (!context.mounted) return;
    if (!ios) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    // A Cupertino page has no Material Scaffold. Announce the result
    // without moving the list or requiring another tap to close an alert.
    final entry = OverlayEntry(
      builder: (overlay) => Positioned(
        left: 24,
        right: 24,
        bottom: MediaQuery.paddingOf(overlay).bottom + 80,
        child: IgnorePointer(
          child: Semantics(
            liveRegion: true,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: CupertinoColors.label.resolveFrom(overlay),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                      color: CupertinoColors.systemBackground.resolveFrom(
                        overlay,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(entry);
    Timer(const Duration(seconds: 3), () {
      entry.remove();
      entry.dispose();
    });
  }

  var forSongs = target.forSongs;
  Future<_Action?> review({Uint8List? prepared}) {
    final live = prepared == null ? target.playingImage : null;
    final image = prepared ?? target.current ?? live;
    final search = image == null && remote.canSearchCover(target);
    final full =
        target.current == null &&
        remote.covers.personalCount >= CoverStore.personalLimit;
    return showLocalMediaDialog<_Action>(
      context: context,
      changes: remote,
      current: current,
      builder: (dialog) {
        Widget button(String text, _Action? value) {
          void press() => Navigator.of(dialog).pop(value);
          return ios
              ? CupertinoDialogAction(
                  onPressed: press,
                  isDestructiveAction: value == _Action.remove,
                  isDefaultAction: value == _Action.use,
                  child: Text(text),
                )
              : TextButton(onPressed: press, child: Text(text));
        }

        return StatefulBuilder(
          builder: (context, refresh) {
            final askFolder = target.isFolder && image != null && !full;
            final changed =
                askFolder && prepared == null && forSongs != target.forSongs;
            const option = 'Also use for songs without a cover in this folder';
            void toggle() => refresh(() => forSongs = !forSongs);
            return AlertDialog.adaptive(
              title: Text(
                prepared != null
                    ? 'Use this cover?'
                    : live != null && target.current == null
                    ? 'Keep this cover?'
                    : image == null
                    ? 'Add a cover'
                    : 'Your cover',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 12),
                    if (image != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(image, width: 96, height: 96),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Text(
                      target.title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (target.artist.isNotEmpty) Text(target.artist),
                    const SizedBox(height: 10),
                    Text(
                      full
                          ? 'This phone has ${CoverStore.personalLimit} personal covers. Remove one before adding another.'
                          : target.player && live != null
                          ? target.current == null
                                ? 'Keep a small copy for this recording on this phone. It appears in Player and Lyrics when the source has no cover.'
                                : 'You have an offline cover for this recording. Keep it, remove it or replace it with the picture in Player.'
                          : target.player
                          ? prepared != null
                                ? 'Use this picture for this recording in Player and Lyrics on this phone? Library and Queue stay unchanged.'
                                : image != null
                                ? 'This picture appears only in Player and Lyrics on this phone. A cover from the player takes priority.'
                                : 'Choose a JPEG or PNG up to 8 MB. A small preview stays on this phone for Player and Lyrics.'
                          : prepared != null
                          ? 'Save this preview for this item on this phone only? Your music stays unchanged.'
                          : live != null
                          ? target.current == null
                                ? 'Keep a small copy of the current picture for this row on this phone. The original music stays unchanged.'
                                : 'This row has a personal cover. You can replace it with the picture in Player.'
                          : target.coveredFolder
                          ? 'The folder now has its own picture. This choice can still fill blank songs.'
                          : target.inherited
                          ? 'This song uses the folder picture. Choose another picture for this song only.'
                          : image != null
                          ? 'Changes here only affect this phone.'
                          : 'Use a local JPEG or PNG up to 8 MB. Only a small square preview is saved on this phone.',
                    ),
                    if (search) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Search the player’s downloads for this song. This opens '
                        'search results and can wake the player. Only an exact '
                        'match can fill this cover.',
                      ),
                    ],
                    if (askFolder) ...[
                      const SizedBox(height: 8),
                      Semantics(
                        checked: forSongs,
                        enabled: true,
                        label: option,
                        onTap: toggle,
                        excludeSemantics: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: toggle,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Row(
                              children: [
                                Icon(
                                  ios
                                      ? forSongs
                                            ? CupertinoIcons
                                                  .checkmark_square_fill
                                            : CupertinoIcons.square
                                      : forSongs
                                      ? Icons.check_box
                                      : Icons.check_box_outline_blank,
                                  color: forSongs
                                      ? (ios
                                            ? CupertinoColors.activeBlue
                                                  .resolveFrom(context)
                                            : Theme.of(
                                                context,
                                              ).colorScheme.primary)
                                      : null,
                                ),
                                const SizedBox(width: 9),
                                const Expanded(
                                  child: Text(
                                    option,
                                    textAlign: TextAlign.start,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                button(full ? 'Close' : 'Cancel', null),
                if (search) button('Search downloads', _Action.search),
                if (!changed &&
                    !full &&
                    prepared == null &&
                    target.current != null)
                  button('Remove cover', _Action.remove),
                if (live != null && !full)
                  button(
                    target.current == null ? 'Keep cover' : 'Use Player cover',
                    _Action.playing,
                  ),
                if (changed)
                  button('Save changes', _Action.apply)
                else if (!full && live == null)
                  button(
                    prepared != null
                        ? 'Save cover'
                        : image == null
                        ? 'Choose image'
                        : 'Change image',
                    prepared != null ? _Action.use : _Action.choose,
                  ),
              ],
            );
          },
        );
      },
    );
  }

  try {
    final action = await review();
    if (action == null || !current()) return;
    if (action == _Action.search) return remote.searchCover(target);
    Uint8List? preview = action == _Action.apply ? target.current : null;
    if (action == _Action.playing) {
      preview = await preparePersonalCover(target.playingImage!);
      if (!current()) return;
      if (preview == null) {
        notice('This picture couldn’t be saved.');
        return;
      }
      if (target.current != null &&
          await review(prepared: preview) != _Action.use) {
        return;
      }
      if (!current()) return;
    } else if (action == _Action.choose) {
      final result = await remote.bridge.call('pickCoverFile');
      if (result == null) return;
      if (remote.lyricReaderHidden) {
        final visible = Completer<void>();
        void changed() {
          if (!remote.lyricReaderHidden && !visible.isCompleted) {
            visible.complete();
          }
        }

        remote.addListener(changed);
        try {
          await visible.future.timeout(const Duration(seconds: 15));
        } finally {
          remote.removeListener(changed);
        }
      }
      if (!current()) return;
      preview = result is Uint8List ? await preparePersonalCover(result) : null;
      if (!current()) return;
      if (preview == null) throw const FormatException();
      if (await review(prepared: preview) != _Action.use || !current()) return;
    }
    if (!await remote.setPersonalCover(
      target,
      preview,
      forSongs: preview != null && forSongs,
    )) {
      notice('Couldn’t update this cover. Check the list and available space.');
    } else {
      notice(
        preview == null
            ? 'Personal cover removed.'
            : 'Cover saved on this phone.',
      );
    }
  } catch (_) {
    if (current()) notice('Choose a local JPEG or PNG up to 8 MB.');
  }
}
