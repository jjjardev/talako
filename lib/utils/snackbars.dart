import 'dart:async';

import 'package:flutter/material.dart';

int _latestSeq = 0;

/// Shows a [SnackBar] that is guaranteed to dismiss itself.
///
/// The framework's auto-hide timer occasionally never fires on some devices
/// when the snackbar is shown around route transitions (lingering snackbars
/// were reported across v2.4.1, v2.4.2 and v2.5.x). This wrapper arms a
/// watchdog: shortly after [duration] elapses, if this snackbar is somehow
/// still open, it is hidden explicitly.
///
/// Safety properties:
/// - The watchdog cancels the moment the snackbar closes (any reason).
/// - It only fires while this snackbar is the newest one shown, so a newer
///   snackbar is never dismissed by an older watchdog. Older queued bars are
///   drained naturally: each new bar's watchdog hides whatever is at the head
///   of the queue until the new bar itself closes.
/// Maps an exception to a plain, actionable message for the user (DB-29).
/// The raw exception belongs in logs only — shop owners cannot act on a
/// SQLite/FileSystemException paragraph.
String userErrorMessage(
  Object e, {
  String fallback = 'Something went wrong. Please try again.',
}) {
  final text = e.toString();
  if (text.contains('not a valid') || text.contains('no ledger')) {
    return "That doesn't look like a TalaKo backup file. Choose a backup you exported from TalaKo and try again.";
  }
  if (text.contains('newer version')) {
    return 'That file is from a newer version of TalaKo. Update the app, then try again.';
  }
  if (text.contains('checksum') ||
      text.contains('mismatch') ||
      text.contains('missing')) {
    return "The file looks damaged or incomplete. Try exporting the backup again.";
  }
  if (text.contains('empty') || text.contains('not a TalaKo database')) {
    return "That file isn't a valid TalaKo database. Choose a .db backup exported from TalaKo.";
  }
  return fallback;
}

ScaffoldFeatureController<SnackBar, SnackBarClosedReason>
showAutoDismissSnackBar(
  ScaffoldMessengerState messenger, {
  required String message,
  // Duration policy (DA-22): 8s when an Undo action needs reading time,
  // 4s for plain confirmations. Long enough for a shop owner handling cash
  // to notice and undo a money-affecting action before expiry.
  Duration? duration,
  SnackBarAction? action,
  Duration watchdogTick = const Duration(milliseconds: 500),
  IconData? icon,
}) {
  duration ??= action != null
      ? const Duration(seconds: 8)
      : const Duration(seconds: 4);
  final seq = ++_latestSeq;

  final controller = messenger.showSnackBar(
    SnackBar(
      content: icon == null
          ? Text(message)
          : Row(
              children: [
                Icon(icon, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(message)),
              ],
            ),
      duration: duration,
      action: action,
    ),
  );

  const maxTicks = 120; // absolute lifetime cap (~1 min) - never leak a timer
  final deadlineTicks =
      (duration + const Duration(milliseconds: 250)).inMilliseconds ~/
      watchdogTick.inMilliseconds;
  var ticks = 0;

  Timer? watchdog;
  watchdog = Timer.periodic(watchdogTick, (timer) {
    ticks++;
    if (ticks > maxTicks) {
      timer.cancel();
      return;
    }
    if (seq != _latestSeq) return;
    if (ticks >= deadlineTicks) {
      messenger.hideCurrentSnackBar();
    }
  });

  unawaited(controller.closed.whenComplete(() => watchdog?.cancel()));

  return controller;
}
