// Texts of offline copies.

import '../../files/ui/files_format.dart' show formatSize, formatWhen;
import '../data/offline_copies.dart';

abstract final class CopyTexts {
  static const title = 'Keep offline copy';
  static const titleOn = 'Offline copy';
  static const sub = 'Download this project so you can read it without a connection.';
  static const more = 'Changes sync by themselves while the computer is connected. Files that git ignores are left out.';
  static const measuring = 'Checking the size…';
  static const cancel = 'Cancel';
  static const close = 'Close';
  static const retry = 'Try again';
  static const syncNow = 'Sync now';

  static const confirmTitle = 'Keep this folder offline?';
  static const keep = 'Keep offline';
  static String confirm(String name, CopyPlan p) =>
      '"$name" is ${formatSize(p.bytes)} in total (${files(p.files)}). Keep it on this device?\n\n'
      'Make sure you have enough storage${p.free == null ? '' : ': this device has ${formatSize(p.free!)} free'}. '
      'Syncing also uses mobile data when there is no Wi-Fi.';
  static const tooBigTitle = 'Not enough space';
  static String tooBig(String name, CopyPlan p) =>
      '"$name" is ${formatSize(p.bytes)} in total and this device has ${formatSize(p.free!)} free. '
      'Make some room first; about 200 MB always stays free.';

  static const removeTitle = 'Remove offline copy?';
  static const removeText = "Files on your computer won't be affected.";
  static const remove = 'Remove';

  static String count(int n) {
    final s = '$n';
    return [for (var i = 0; i < s.length; i++) '${i > 0 && (s.length - i) % 3 == 0 ? ',' : ''}${s[i]}'].join();
  }

  static String files(int n) => n == 1 ? '1 file' : '${count(n)} files';

  static String ago(DateTime at, DateTime now) {
    final d = now.difference(at);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return formatWhen(at, now);
  }

  static String state(OfflineCopy c, {required bool online, required String computer, required DateTime now}) {
    final last = c.synced == null ? null : ago(c.synced!, now);
    return switch (c.phase) {
      CopyPhase.waiting => online ? 'Waiting to sync' : 'Computer offline · not synced yet',
      CopyPhase.checking => 'Checking files…',
      CopyPhase.syncing => 'Syncing · ${count(c.done)} of ${files(c.total)}',
      CopyPhase.synced when !online => 'Computer offline · last synced $last',
      CopyPhase.synced when c.skipped > 0 => 'Synced · ${files(c.skipped)} skipped',
      CopyPhase.synced => 'Synced · $last',
      CopyPhase.behind => 'Out of date · ${files(c.left)} to sync',
      CopyPhase.noSpace => 'Not enough space · needs ${formatSize(c.need)} more',
      CopyPhase.failed => problem(c.problem, computer),
    };
  }

  static String problem(CopyProblem? p, String computer) => switch (p) {
    CopyProblem.old => 'Update playdown-remote on $computer to keep offline copies',
    CopyProblem.notPaired => '$computer no longer lists this device',
    CopyProblem.notAllowed => 'This device can only get files in folders open in Playdown',
    CopyProblem.gone => 'This folder is no longer on the computer',
    CopyProblem.tooMany => 'This folder has more than 100,000 files',
    CopyProblem.storage => "Couldn't save it on this device",
    _ => 'Sync failed',
  };

  static const unreachable = "Couldn't reach the computer. Try again when it is connected.";
}
