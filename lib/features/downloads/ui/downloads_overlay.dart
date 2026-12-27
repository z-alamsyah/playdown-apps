// The files on their way to this device, over every screen: a small card for
// each, with what it can do now. Nothing is drawn while there are none.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/shell/adaptive.dart';
import '../../../app/shell/phone_shell.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../../files/ui/files_providers.dart' show filesComputerNameProvider;
import '../data/downloads.dart';
import '../data/file_saver.dart';
import 'download_texts.dart';

/// Whether a sheet, menu or dialog is open on the navigator it observes.
class OpenPopups extends NavigatorObserver {
  final ValueNotifier<bool> any = ValueNotifier(false);
  final Set<Route<Object?>> _open = {};

  void _changed() {
    void set() => any.value = _open.isNotEmpty;
    // The navigator may be building now.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => set());
    } else {
      set();
    }
  }

  void _gone(Route<Object?>? route) {
    if (_open.remove(route)) _changed();
  }

  void _came(Route<Object?>? route) {
    if (route is PopupRoute<Object?> && _open.add(route)) _changed();
  }

  @override
  void didPush(Route<Object?> route, Route<Object?>? previousRoute) => _came(route);
  @override
  void didPop(Route<Object?> route, Route<Object?>? previousRoute) => _gone(route);
  @override
  void didRemove(Route<Object?> route, Route<Object?>? previousRoute) => _gone(route);
  @override
  void didReplace({Route<Object?>? newRoute, Route<Object?>? oldRoute}) {
    _gone(oldRoute);
    _came(newRoute);
  }
}

class DownloadsOverlay extends ConsumerWidget {
  const DownloadsOverlay({super.key, required this.popups, required this.child});

  /// The cards are over everything, so they give way to these.
  final OpenPopups popups;

  final Widget child;

  /// Cards at once; the rest are counted.
  static const most = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = [
      for (final d in ref.watch(downloadsProvider))
        if (!d.hidden) d,
    ];
    final wide = isTabletLayout(context);
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    // Above the toolbar of the phone's home, or the keyboard.
    final bottom = keyboard > 0 ? keyboard + PdSpace.s8 : media.padding.bottom + (wide ? PdSpace.s16 : PhoneShell.toolbar);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        if (all.isNotEmpty)
          Positioned(
            left: wide ? null : PdSpace.s8,
            right: wide ? PdSpace.s16 : PdSpace.s8,
            width: wide ? 380 : null,
            bottom: bottom,
            child: ValueListenableBuilder(
              valueListenable: popups.any,
              builder: (_, away, cards) => Visibility(visible: !away, maintainState: true, child: cards!),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (all.length > most)
                      Padding(
                        padding: const EdgeInsets.only(bottom: PdSpace.s6),
                        child: Text(DownloadTexts.more(all.length - most), style: PdText.small, textAlign: TextAlign.center),
                      ),
                    for (final d in all.reversed.take(most).toList().reversed)
                      Padding(
                        key: ValueKey(('download', d.id)),
                        padding: const EdgeInsets.only(top: PdSpace.s6),
                        child: DownloadCard(d),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class DownloadCard extends ConsumerStatefulWidget {
  const DownloadCard(this.download, {super.key});

  final Download download;

  @override
  ConsumerState<DownloadCard> createState() => _DownloadCardState();
}

class _DownloadCardState extends ConsumerState<DownloadCard> {
  /// Instead of the state: what a button came to.
  String? _said;

  Downloads get _all => ref.read(downloadsProvider.notifier);

  Future<void> _do(Future<bool> Function(FileSaver, String) what, String orElse) async {
    var ok = false;
    try {
      ok = await what(ref.read(fileSaverProvider), widget.download.saved!.uri);
    } on SaveError {
      // said below
    }
    if (mounted) setState(() => _said = ok ? null : orElse);
  }

  void _open() => unawaited(_do((s, uri) => s.open(uri), DownloadTexts.noApp));
  void _share() => unawaited(_do((s, uri) => s.share(uri), DownloadTexts.couldntShare));

  @override
  Widget build(BuildContext context) {
    final d = widget.download;
    final computer = ref.watch(filesComputerNameProvider(d.computer));
    final failed = d.phase == DownloadPhase.failed;
    final state = _said ?? DownloadTexts.state(d, computer.isEmpty ? 'the computer' : computer);
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(PdSpace.s14, PdSpace.s8, PdSpace.s4, PdSpace.s8),
        decoration: BoxDecoration(
          color: PdColors.high,
          border: Border.all(color: PdColors.border),
          borderRadius: BorderRadius.circular(PdRadius.r16),
          boxShadow: const [BoxShadow(color: PdColors.shadow50, blurRadius: PdShadowBlur.css16, offset: Offset(0, 6))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  d.phase == DownloadPhase.done ? PdIcons.check : PdIcons.download,
                  size: 20,
                  color: failed ? PdColors.danger : (d.phase == DownloadPhase.done ? PdColors.ok : PdColors.primary),
                ),
                const SizedBox(width: PdSpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.name, style: PdText.body, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(state, style: PdText.small, maxLines: 3, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                // No tooltip: there is no Overlay for it above the screens.
                Semantics(
                  label: d.over ? DownloadTexts.close : DownloadTexts.hide,
                  child: PdIconButton(
                    d.over ? PdIcons.close : PdIcons.down,
                    size: 40,
                    iconSize: 19,
                    onPressed: () => d.over ? _all.remove(d.id) : _all.hide(d.id),
                  ),
                ),
              ],
            ),
            if (!d.over)
              Padding(
                padding: const EdgeInsets.only(top: PdSpace.s8, right: PdSpace.s10),
                child: LinearProgressIndicator(
                  // Not moving while it waits.
                  value: d.progress ?? (d.phase == DownloadPhase.running ? null : 0),
                  minHeight: 3,
                  color: PdColors.primary,
                  backgroundColor: PdColors.border,
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                children: [
                  if (!d.over) PdButton.text(DownloadTexts.cancel, onPressed: () => _all.remove(d.id)),
                  if (failed) PdButton.text(DownloadTexts.tryAgain, onPressed: () => _all.retry(d.id)),
                  if (d.saved case final s?) ...[
                    if (s.place != null) PdButton.text(DownloadTexts.open, onPressed: _open),
                    PdButton.text(s.place == null ? DownloadTexts.save : DownloadTexts.share, onPressed: _share),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
