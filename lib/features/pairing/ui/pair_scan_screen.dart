// Scanner (PAIR-2, D-3): the camera full screen with a close button, a
// frame and the how-to line (Tauri: .scan-ui in TabletApp.svelte). A
// pairing QR starts pairing and hands over to the progress screen; anything
// else goes back to Add with a note.
//
// Owner: W1-D (pairing + computers UI).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/wiring.dart' show fallbackDeviceName;
import '../data/pairing.dart';
import 'pair_flow.dart';
import 'pair_routes.dart';
import 'pair_widgets.dart';
import 'qr_camera.dart';

class PairScanScreen extends ConsumerStatefulWidget {
  const PairScanScreen({super.key});

  @override
  ConsumerState<PairScanScreen> createState() => _PairScanScreenState();
}

class _PairScanScreenState extends ConsumerState<PairScanScreen> {
  bool _done = false;

  void _onCode(String raw) {
    if (_done || !mounted) return;
    final link = parsePairLink(raw);
    _done = true;
    if (link == null) {
      ref.read(pairScanNoteProvider.notifier).set(PairTexts.notPairingQr);
      pairBack(context);
      return;
    }
    final typed = ref.read(pairDeviceNameProvider).trim();
    ref
        .read(pairFlowProvider.notifier)
        .start(addrs: link.addrs, code: link.code, deviceName: typed.isEmpty ? fallbackDeviceName() : typed);
    replaceWithPairWait(context);
  }

  void _onError(QrCameraError e) {
    if (_done || !mounted) return;
    _done = true;
    ref.read(pairScanNoteProvider.notifier).set(e.permissionDenied ? PairTexts.noCamera : PairTexts.cameraFailed(e.message));
    pairBack(context);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final camera = ref.watch(qrCameraBuilderProvider);
    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          camera(context, onCode: _onCode, onError: _onError),
          const _ScanFrame(),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Container(
              color: PdColors.bg.withValues(alpha: .7),
              padding: EdgeInsets.only(top: pad.top),
              child: PdAppBar(
                title: PairTexts.scanTitle,
                actions: const [],
                onBack: () => pairBack(context),
              ),
            ),
          ),
          Positioned(
            left: PdSpace.s24,
            right: PdSpace.s24,
            bottom: pad.bottom + PdSpace.s30,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16, vertical: PdSpace.s12),
              decoration: BoxDecoration(
                color: PdColors.bg.withValues(alpha: .8),
                borderRadius: BorderRadius.circular(PdRadius.r16),
              ),
              child: richRuns(
                PairTexts.howTo,
                PdText.where.copyWith(color: PdColors.text, height: PdLineHeight.preview),
                align: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A square frame in the middle, where the QR code goes.
class _ScanFrame extends StatelessWidget {
  const _ScanFrame();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: LayoutBuilder(
        builder: (context, c) {
          final side = (c.biggest.shortestSide * .66).clamp(160.0, 320.0);
          return Container(
            width: side,
            height: side,
            decoration: BoxDecoration(
              border: Border.all(color: PdColors.primary, width: 3),
              borderRadius: BorderRadius.circular(PdRadius.r16),
            ),
            child: const Align(
              alignment: Alignment.center,
              child: Icon(PdIcons.qr, size: 28, color: Color(0x6658A6FF)),
            ),
          );
        },
      ),
    ),
  );
}
