import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Dismiss only this local review if its player, recording or destination
/// disappears. Never pop a newer route or restore an interrupted decision.
Future<T?> showLocalMediaDialog<T>({
  required BuildContext context,
  required Listenable changes,
  required bool Function() current,
  required WidgetBuilder builder,
}) async {
  if (!context.mounted || !current()) return null;
  final navigator = Navigator.of(context, rootNavigator: true);
  final ios = Theme.of(context).platform == TargetPlatform.iOS;
  final Route<T> review = ios
      ? CupertinoDialogRoute<T>(context: context, builder: builder)
      : DialogRoute<T>(context: context, builder: builder);
  var retired = false;
  void invalidate() {
    if (retired || current()) return;
    retired = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (review.isActive) review.navigator?.removeRoute(review);
    });
  }

  changes.addListener(invalidate);
  try {
    final result = await navigator.push(review);
    return !retired && context.mounted && current() ? result : null;
  } finally {
    changes.removeListener(invalidate);
  }
}
