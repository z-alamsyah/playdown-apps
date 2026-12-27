// Settings > Storage: what this device keeps, against its limit, with
// "Clean up now" and "Clear browser cache". The phone opens it as a page; the
// tablet shows [StorageSection] as one of its sections.

import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../screens/phone_c/widgets/common.dart' show PcPage;
import '../../../ui/chrome/chrome.dart';
import '../../files/ui/files_format.dart' show baseName;
import '../../files/ui/files_providers.dart' show filesComputerNameProvider;
import '../../offline_copy/data/offline_copies.dart' show offlineCopiesProvider;
import '../../offline_copy/ui/copy_dialog.dart' show showCopyDialog;
import '../../settings/ui/settings_widgets.dart' show settingsBack;
import '../housekeeper.dart';
import '../limits.dart';
import '../providers.dart';

abstract final class StorageTexts {
  static const title = 'Storage';
  static const sub = 'Offline copies and clean-up';
  static const measuring = 'Measuring…';
  static String used(String n, String of) => '$n of $of used';
  static String why(DiskLimits l) => l == DiskLimits.many
      ? 'More than ${DiskLimits.fewSessions} sessions were opened here in the last 7 days, so up to 1 GB is kept.'
      : 'Up to 500 MB is kept, or 1 GB with more than ${DiskLimits.fewSessions} sessions opened in 7 days. '
            'The chats opened longest ago go first; they stay on your computer.';
  static const chats = 'Chats';
  static const chatsSub = 'Kept so they open at once, also offline';
  static const openFiles = 'Files open in the editor';
  static const openFilesSub = 'Go when the file is closed';
  static const other = 'Folders, meters, drafts and settings';
  static const outside = 'Not counted';
  static const attachments = 'Attachments not sent yet';
  static const attachmentsSub = 'Go when the message is sent';
  static const browser = 'Browser';
  static const browserSub = 'Cache, cookies and site data';
  static const temporary = 'Temporary files';
  static const copies = 'Projects kept offline';
  static const copiesSub = 'Go when you turn them off';
  static const clean = 'Clean up now';
  static const cleaning = 'Cleaning up…';
  static const cleaned = 'Cleaned up';
  static const clearCache = 'Clear browser cache';
  static const clearCacheSub = 'You stay signed in to sites';
}

String storageSize(int n) {
  if (n >= 1000 * mb) return '${(n / (1000 * mb)).toStringAsFixed(n % (1000 * mb) == 0 ? 0 : 1)} GB';
  if (n >= 10 * mb) return '${n ~/ mb} MB';
  if (n >= mb ~/ 10) return '${(n / mb).toStringAsFixed(1)} MB';
  return n == 0 ? '0 KB' : '${(n / 1024).ceil()} KB';
}

final storageUseProvider = FutureProvider.autoDispose<StorageUse?>(
  (ref) async => ref.watch(housekeeperProvider)?.measure(),
);

class StorageSection extends ConsumerStatefulWidget {
  const StorageSection({super.key, this.tablet = false});

  final bool tablet;

  @override
  ConsumerState<StorageSection> createState() => _StorageSectionState();
}

class _StorageSectionState extends ConsumerState<StorageSection> {
  bool _busy = false;
  bool _done = false;

  Future<void> _run(Future<void> Function(Housekeeper h) what) async {
    final h = ref.read(housekeeperProvider);
    if (h == null || _busy) return;
    setState(() => _busy = true);
    try {
      await what(h);
    } finally {
      if (mounted) {
        ref.invalidate(storageUseProvider);
        setState(() {
          _busy = false;
          _done = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final side = widget.tablet ? 0.0 : PdSpace.s16;
    final pad = EdgeInsets.fromLTRB(side, PdSpace.s10, PdSpace.s16, PdSpace.s10);
    final header = EdgeInsets.fromLTRB(side, PdSpace.s16, PdSpace.s16, PdSpace.s6);
    final help = PdText.small.copyWith(height: PdLineHeight.settingsHelp);
    final u = ref.watch(storageUseProvider).value;
    final copies = ref.watch(offlineCopiesProvider);

    Widget row(String title, int bytes, [String? sub]) => PdSettingsRow(
      title: title,
      subtitle: sub,
      padding: pad,
      trailing: Text(storageSize(bytes), style: PdText.small),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdSettingsHeader(StorageTexts.title, padding: header),
        if (u == null)
          Padding(
            padding: pad,
            child: Text(StorageTexts.measuring, style: help),
          )
        else ...[
          Padding(
            padding: EdgeInsets.fromLTRB(side, 0, PdSpace.s16, PdSpace.s8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(StorageTexts.used(storageSize(u.counted), storageSize(u.limits.total)), style: PdText.body),
                const SizedBox(height: PdSpace.s8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: (u.counted / u.limits.total).clamp(0.0, 1.0),
                    minHeight: 6,
                    color: PdColors.primary,
                    backgroundColor: PdColors.outline,
                  ),
                ),
                const SizedBox(height: PdSpace.s8),
                Text(StorageTexts.why(u.limits), style: help),
              ],
            ),
          ),
          row(StorageTexts.chats, u.chats, StorageTexts.chatsSub),
          row(StorageTexts.other, u.other),
          if (u.limits.countsOpenFiles) row(StorageTexts.openFiles, u.openFiles, StorageTexts.openFilesSub),
          PdSettingsHeader(StorageTexts.outside, padding: header),
          if (!u.limits.countsOpenFiles) row(StorageTexts.openFiles, u.openFiles, StorageTexts.openFilesSub),
          row(StorageTexts.attachments, u.attachments, StorageTexts.attachmentsSub),
          row(StorageTexts.temporary, u.temporary),
          // iOS keeps web data where the app cannot count it.
          if (!Platform.isIOS) row(StorageTexts.browser, u.browser, StorageTexts.browserSub),
          if (copies.isNotEmpty) ...[
            row(StorageTexts.copies, copies.values.fold(0, (n, c) => n + c.bytes), StorageTexts.copiesSub),
            for (final e in copies.entries)
              PdSettingsRow(
                title: baseName(e.key.root),
                subtitle: ref.watch(filesComputerNameProvider(e.key.computer)),
                padding: pad.add(const EdgeInsets.only(left: PdSpace.s16)).resolve(TextDirection.ltr),
                trailing: Text(storageSize(e.value.bytes), style: PdText.small),
                onTap: () => showCopyDialog(context, e.key),
              ),
          ],
        ],
        Padding(
          padding: EdgeInsets.fromLTRB(side, PdSpace.s12, PdSpace.s16, PdSpace.s4),
          child: Wrap(
            spacing: PdSpace.s8,
            runSpacing: PdSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PdButton.fill(
                _busy ? StorageTexts.cleaning : (_done ? StorageTexts.cleaned : StorageTexts.clean),
                key: const ValueKey('storage-clean'),
                onPressed: _busy ? null : () => _run((h) => h.cleanNow()),
              ),
              if (Platform.isAndroid || Platform.isIOS)
                PdButton(
                  StorageTexts.clearCache,
                  key: const ValueKey('storage-web'),
                  onPressed: _busy ? null : () => _run((h) => h.clearWebCache()),
                ),
            ],
          ),
        ),
        if (Platform.isAndroid || Platform.isIOS)
          Padding(
            padding: EdgeInsets.fromLTRB(side, PdSpace.s4, PdSpace.s16, PdSpace.s10),
            child: Text(StorageTexts.clearCacheSub, style: help),
          ),
      ],
    );
  }
}

class StoragePage extends StatelessWidget {
  const StoragePage({super.key});

  @override
  Widget build(BuildContext context) => PcPage(
    content: [
      PdAppBar(onBack: () => settingsBack(context), title: StorageTexts.title),
      Expanded(
        child: ListView(
          key: const ValueKey('storage-list'),
          padding: const EdgeInsets.only(bottom: 10),
          children: const [StorageSection()],
        ),
      ),
    ],
  );
}
