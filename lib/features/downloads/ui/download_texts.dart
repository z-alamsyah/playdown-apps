// Texts of downloads (the design does not draw them, D-3).

import '../../files/ui/files_format.dart' show formatSize;
import '../data/download_source.dart';
import '../data/downloads.dart';
import '../data/file_saver.dart';

abstract final class DownloadTexts {
  static const download = 'Download';
  static String downloadOf(int? size) => size == null ? download : '$download (${formatSize(size)})';
  static const open = 'Open';
  static const share = 'Share';

  /// iOS: where to keep it is chosen in the share sheet.
  static const save = 'Save or share';
  static const cancel = 'Cancel';
  static const tryAgain = 'Try again';
  static const hide = 'Hide';
  static const close = 'Close';
  static const noApp = 'No app on this device opens it.';
  static const couldntShare = "Couldn't share it.";
  static String more(int n) => '+$n more';

  static String state(Download d, String computer) => switch (d.phase) {
    DownloadPhase.queued => 'Waiting for the others',
    DownloadPhase.waiting => 'Waiting for $computer…',
    DownloadPhase.running when d.total == null => 'Starting…',
    DownloadPhase.running => '${formatSize(d.got)} of ${formatSize(d.total!)}',
    DownloadPhase.done when d.saved?.place == null => 'Downloaded. Choose where to keep it.',
    DownloadPhase.done => 'Saved in ${d.saved!.place}',
    DownloadPhase.failed => _why(d.error, computer),
  };

  static String _why(Object? e, String computer) => switch (e) {
    DownloadRefusal.old => 'Update playdown-remote on $computer to download files.',
    DownloadRefusal.notPaired => '$computer no longer lists this device.',
    DownloadRefusal.notAllowed => 'This device can only get files in folders open in Playdown.',
    DownloadRefusal.unreadable => '$computer does not let Playdown read this file.',
    DownloadRefusal.gone => 'This file is no longer on the computer.',
    DownloadRefusal.notFile => 'Only files can be downloaded.',
    DownloadRefusal.failed => '$computer could not read this file.',
    SaveError(code: 'full') => 'There is not enough space on this device.',
    SaveError(code: 'unsupported') => 'Downloads need Android 10 or newer.',
    SaveError() => "Couldn't save it on this device.",
    _ => 'The connection to $computer was lost.',
  };
}
