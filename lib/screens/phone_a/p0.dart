// P0 · First open (notification permission)
// Owner: W1-D (was phone_a). Reference: design/reference/00-P0.png
// Route screen (/welcome, see lib/app/router.dart): the start route while no
// computer is saved (PAIR-1).
//
// Welcome hero + "Pair a computer" (opens the pairing Add screen). On first
// open the notification permission is asked once, before pairing; a refusal
// blocks nothing (P9 can ask again).
//  - Live (store wired): the system dialog is asked through W1-B's
//    notifyPermissionProvider.askOnceAtFirstOpen(); Android / iOS draw it.
//  - Mock (goldens, gallery): the design's drawn dialog (scrim .55 over
//    everything, status bar included); either answer closes it.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../features/computers/ui/providers.dart' show computersLiveProvider;
import '../../features/pairing/ui/pair_routes.dart';
import '../../platform/notify.dart';
import '../../ui/chrome/chrome.dart';

class P0Screen extends ConsumerStatefulWidget {
  const P0Screen({super.key});

  @override
  ConsumerState<P0Screen> createState() => _P0ScreenState();
}

class _P0ScreenState extends ConsumerState<P0Screen> {
  /// The drawn permission dialog (mock mode only).
  bool _askNotifications = true;

  @override
  void initState() {
    super.initState();
    if (ref.read(computersLiveProvider)) {
      _askNotifications = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(notifyPermissionProvider.notifier).askOnceAtFirstOpen().catchError((_) => null);
      });
    }
  }

  void _answer(bool allowed) => setState(() => _askNotifications = false);

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: PdColors.bg,
      child: Stack(
        children: [
          Positioned.fill(child: _Welcome(onPair: () => openPairing(context))),
          if (_askNotifications) ...[
            const Positioned.fill(child: PdScrim()),
            Positioned(
              left: PdSpace.s24,
              right: PdSpace.s24,
              top: 210,
              child: PdSystemDialog(
                icon: PdIcons.bell,
                title: [
                  TextSpan(text: Mock.notifDialogTitle.$1),
                  TextSpan(
                    text: Mock.notifDialogTitle.$2,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: Mock.notifDialogTitle.$3),
                ],
                buttons: [
                  PdSystemDialogButton(Mock.notifAllow, primary: true, onTap: () => _answer(true)),
                  PdSystemDialogButton(Mock.notifDeny, onTap: () => _answer(false)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// `.hero` (logo, title, body, centred in the free space) and the
/// `.full` "Pair a computer" button with 30px bottom padding.
class _Welcome extends StatelessWidget {
  const _Welcome({required this.onPair});

  final VoidCallback onPair;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: pad.top),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const PdLogo(letter: Mock.logoLetter),
                const SizedBox(height: PdSpace.s12 + PdSpace.s8),
                Text(
                  Mock.welcomeTitle,
                  textAlign: TextAlign.center,
                  style: PdText.body.copyWith(fontSize: PdFontSize.s24),
                ),
                const SizedBox(height: PdSpace.s12),
                Text(
                  Mock.welcomeBody,
                  textAlign: TextAlign.center,
                  style: PdText.body.copyWith(
                    fontSize: PdFontSize.s14_5,
                    height: PdLineHeight.hero,
                    color: PdColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
        PdFullButtons.primary(
          Mock.welcomeButton,
          onPressed: onPair,
          padding: EdgeInsets.fromLTRB(
            PdSpace.s24,
            PdSpace.s18,
            PdSpace.s24,
            30 + pad.bottom - PdSize.gestureBar,
          ),
        ),
      ],
    );
  }
}
