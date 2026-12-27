// P6 · Computers
// Owner: W1-D (was phone_c). Reference: design/reference/15-P6.png
// Route screen (see lib/app/router.dart).
//
// Mockup: <!-- P6 Computers --> (.appbar, .scroll padding-top 4, .card
// padding 14, .fab, .nav). CPU / RAM use the meter colours (green < 60,
// amber 60–85, red > 85).
//
// Live cards (COMP-1): name (alias or computerName), status dot + line
// ("Connected · Tailscale · Full access", "Offline since 13:10 · View only",
// "Connecting…", "Removed"), "N sessions · N needs you · N projects" while
// online, CPU / RAM when the meters are known (wave 5). Offline cards dim to
// .75 with Retry; removed ones offer Forget. Data: meteredComputerViewsProvider (computerViewsProvider + live CPU / RAM, W5-A).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/shell/phone_shell.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../features/computers/ui/computer_avatar.dart';
import '../../features/computers/ui/computer_view.dart';
import '../../features/computers/ui/dialogs.dart';
import '../../features/computers/ui/providers.dart';
import '../../features/meters/meters.dart' show meteredComputerViewsProvider;
import '../../features/pairing/ui/pair_routes.dart';
import '../../features/sessions/ui/phone/home_port.dart' show phoneNeedsYouCountProvider;
import '../../ui/chrome/chrome.dart';
import 'widgets/common.dart';

class P6Screen extends ConsumerWidget {
  const P6Screen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final computers = ref.watch(meteredComputerViewsProvider);
    final actions = ref.read(computerActionsProvider);
    // The Sessions badge is the same needs-you count as on P1.
    final needsYou = ref.watch(phoneNeedsYouCountProvider);
    return RemovedComputerListener(
      child: PhoneShell(
        tab: PhoneTab.computers,
        sessionsBadge: needsYou == 0 ? null : needsYou,
        fab: PdFab(label: Mock.addComputer, onPressed: () => openPairing(context)),
        child: PcSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PdAppBar(
                title: Mock.computersTitle,
              ),
              Expanded(
                child: computers.isEmpty
                    ? const NoComputers()
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                        children: [
                          for (final c in computers)
                            ComputerCard(
                              computer: c,
                              onTap: () => pcPush(context, PcRoutes.computer(c.id)),
                              onRetry: () => actions.retry(c.id),
                              onForget: () => confirmForgetComputer(context, ref, c),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Empty list: how to pair (Tauri "No computers yet").
class NoComputers extends StatelessWidget {
  const NoComputers({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(32, 48, 32, 96),
    children: [
      const Center(child: PdAvatar(icon: PdIcons.pc, size: 64, iconSize: 32)),
      const SizedBox(height: 16),
      Text(ComputerTexts.noComputersTitle, style: pcCss(PdText.cardTitle), textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(
        ComputerTexts.noComputersBody,
        style: PdText.where.copyWith(height: PdLineHeight.preview),
        textAlign: TextAlign.center,
      ),
    ],
  );
}

/// One computer on P6: avatar, name, status line, summary, CPU / RAM, ›.
/// Not-online computers are dimmed to .75; offline ones show Retry,
/// removed ones Forget.
class ComputerCard extends StatelessWidget {
  const ComputerCard({
    super.key,
    required this.computer,
    this.onTap,
    this.onRetry,
    this.onForget,
  });

  final ComputerView computer;
  final VoidCallback? onTap;
  final VoidCallback? onRetry;
  final VoidCallback? onForget;

  @override
  Widget build(BuildContext context) {
    final c = computer;
    return PcTap(
      onTap: onTap,
      radius: PdRadius.r16,
      child: PdCard(
        padding: const EdgeInsets.all(14),
        opacity: c.online ? 1 : .75,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ComputerAvatar(
              c,
              // i-pc at 20px is a 15px-wide screen over a 17px base;
              // Icons.laptop_outlined draws that size at 18px (at 20px its
              // screen is 17px wide).
              iconSize: 18,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PdCardTitle(c.name, style: pcCss(PdText.cardTitle)),
                  const SizedBox(height: 2),
                  PdWhere(c.statusLine, dot: c.dot),
                  if (c.online) ...[
                    if (c.summary.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        c.summary,
                        style: PdText.small,
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ],
                    if (c.cpu != null && c.ram != null) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _Metric(label: 'CPU', percent: c.cpu!),
                          const SizedBox(width: 14),
                          _Metric(label: 'RAM', percent: c.ram!),
                        ],
                      ),
                    ],
                  ] else if (c.canRetry) ...[
                    const SizedBox(height: 10),
                    PdButton(
                      Mock.retry,
                      size: PdButtonSize.small,
                      onPressed: onRetry ?? () {},
                    ),
                  ] else if (c.removed) ...[
                    const SizedBox(height: 10),
                    PdButton(
                      ComputerTexts.forget,
                      size: PdButtonSize.small,
                      foreground: PdColors.danger,
                      onPressed: onForget,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Icon(PdIcons.right, size: 20, color: PdColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.percent});

  final String label;
  final int percent;

  @override
  Widget build(BuildContext context) {
    final base = PdText.where.copyWith(color: PdColors.text);
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(text: '$label '),
          TextSpan(
            text: '$percent%',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: pdMeterColor(percent),
            ),
          ),
        ],
      ),
      style: base,
    );
  }
}
