// P7b · Computer detail ▸ Meters tab, live (MET-1, MET-3). A drop-in for
// the private `_MetersTab` of lib/screens/phone_c/widgets/computer_detail.dart
// (same layout, copied so the golden look is kept), reading the meter
// providers instead of the fixtures:
//
//   * CPU / RAM rings ("10 cores · Normal", "25.0 / 32 GiB · Busy") + legend,
//     from sys_sample every 2 s while the tab is on screen;
//   * Claude limits (5-hour + Weekly bars, "resets in …" counting down) from
//     `limits` (S-D11) else the terminals' status lines (`agent_meters`), the
//     Codex line when the desktop reports it;
//   * Top processes with the "CPU ▾" picker (CPU / RAM), long press → Stop
//     (two steps, full access only, never Playdown itself), Force quit when
//     a process did not quit when asked.
//
// In mock mode (goldens) the providers return the design's numbers.
//
// Owner: W5-A (meters).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../screens/phone_c/widgets/common.dart' show pcCss;
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/computer_view.dart';
import '../data/meter_actions.dart';
import '../data/meter_engine.dart' show MeterError;
import '../data/meter_providers.dart';
import '../meter_texts.dart';
import 'meter_widgets.dart';

class ComputerMetersTab extends ConsumerStatefulWidget {
  const ComputerMetersTab({super.key, required this.computer});

  final ComputerView computer;

  @override
  ConsumerState<ComputerMetersTab> createState() => _ComputerMetersTabState();
}

class _ComputerMetersTabState extends ConsumerState<ComputerMetersTab> with MeterFlashState {
  @override
  Widget build(BuildContext context) {
    final c = widget.computer;
    final sys = ref.watch(computerSysProvider(c.id));
    // Offline: the last readings this device kept, if any.
    if (!c.online && sys.nothing) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(ComputerTexts.noMeters, style: PdText.where, textAlign: TextAlign.center),
      );
    }
    final live = ref.watch(metersLiveProvider);
    final limits = ref.watch(computerLimitsProvider(c.id));
    final procs = ref.watch(computerProcessesProvider(c.id));
    final small = pcCss(PdText.small);
    // Measured: the 13.5px label rows are 17px tall in the reference.
    final line = PdText.body.copyWith(fontSize: PdFontSize.s13_5, height: 17 / 13.5);
    final canStop = live && c.online && !c.viewOnly;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      children: [
        if (live) MeterOfflineBar(computer: c.id, at: sys.at, fetching: sys.fetching),
        ...MeterStill.all(live && !c.online, [
          PdMeterCard(
            children: [
              // Playdown closed there: no rings (the last reading would stay
              // frozen), the note until the next good reading (W5V-1).
              if (sys.playdownClosed)
                MeterNote(MeterTexts.playdownClosed(c.name), top: 0)
              else ...[
                PdRings(
                  children: [
                    MeterRingGauge(percent: sys.cpu, label: 'CPU', caption: sys.cores, sub: sys.cpuWord),
                    MeterRingGauge(percent: sys.ram, label: 'RAM', caption: sys.ramUsed, sub: sys.ramWord),
                  ],
                ),
                const MeterLegend(),
              ],
            ],
          ),
          PdMeterCard(
            title: Mock.claudeLimitsTitle,
            children: [
              MeterClock(
                tick: live,
                builder: (context, now) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (limits.note != null) Text(limits.note!, style: small),
                    if (limits.fiveHour != null) ...[
                      MeterLimitLine(
                        label: Mock.fiveHourLabel,
                        value: [
                          '${limits.fiveHour!.percent}%',
                          ?limits.fiveHour!.resets(now),
                        ].join(' · '),
                        style: line,
                        small: small,
                      ),
                      PdMeterBar(limits.fiveHour!.percent),
                    ],
                    if (limits.weekly != null) ...[
                      // CSS: the bar's 2px bottom margin collapses into the next 8px.
                      if (limits.fiveHour != null) const SizedBox(height: 6),
                      MeterLimitLine(label: Mock.weeklyLabel, value: '${limits.weekly!.percent}%', style: line, small: small),
                      PdMeterBar(limits.weekly!.percent),
                    ],
                    if (limits.codex != null) ...[
                      const SizedBox(height: 6),
                      _CodexLine(
                        codex: limits.codex!,
                        canLogin: live && c.online && !c.viewOnly && limits.loginSupported,
                        onLogin: () => _login(c.id),
                        style: small,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          PdMeterCard(
            title: Mock.topProcesses,
            trailingWidget: Builder(
              builder: (anchor) => MeterSortLabel(
                by: procs.by,
                onTap: live ? () => unawaited(showMeterSortMenu(anchor, ref, c.id, procs.by)) : null,
              ),
            ),
            children: [
              // Measured: the header line with "CPU ▾" is 1px taller here.
              const SizedBox(height: 1),
              if (procs.playdownClosed)
                MeterNote(MeterTexts.playdownClosed(c.name), top: 0)
              else if (!procs.supported)
                const MeterNote(MeterTexts.macOsOnly, top: 0)
              else if (procs.loading)
                const MeterNote(MeterTexts.reading, top: 0)
              else if (procs.rows.isEmpty)
                const MeterNote(MeterTexts.noProcesses, top: 0),
              for (var i = 0; i < procs.rows.length; i++)
                MeterProcessRow(
                  key: ValueKey(procs.rows[i].key),
                  name: procs.rows[i].name,
                  percent: procs.rows[i].percent,
                  first: i == 0,
                  onLongPress: canStop && procs.rows[i].stoppable
                      ? () => unawaited(
                          confirmStopProcess(context, ref, computer: c.id, row: procs.rows[i].row!, flash: flash),
                        )
                      : null,
                ),
              if (flashText != null) MeterNote(flashText!),
            ],
          ),
        ]),
      ],
    );
  }

  Future<void> _login(String computer) async {
    try {
      await ref.read(meterActionsProvider).login(computer, 'codex');
      flash(MeterTexts.loginStarted);
    } on MeterError catch (e) {
      // An older desktop: the line now reads "log in on the computer".
      if (!mounted) return;
      final limits = ref.read(computerLimitsProvider(computer));
      if (limits.loginSupported) flash(e.text);
    }
  }
}

/// "Codex · not logged in · Log in" (Log in in --primary, tappable when the
/// computer can start a login), or "… · log in on the computer"; a logged-in
/// Codex reads "Codex · 5-hour 30% · weekly 12%".
class _CodexLine extends StatelessWidget {
  const _CodexLine({required this.codex, required this.canLogin, required this.onLogin, required this.style});

  final CodexView codex;
  final bool canLogin;
  final VoidCallback onLogin;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (codex.loggedIn) return Text(codex.text, style: style);
    if (canLogin) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(codex.text, style: style),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onLogin,
            child: Text(Mock.codexLogin, style: style.copyWith(color: PdColors.primary)),
          ),
        ],
      );
    }
    // Mock (design): the action is drawn as in the mockup; live without a
    // login on the computer: plain words.
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: codex.text),
          codex.prefix != null
              ? const TextSpan(text: Mock.codexLogin, style: TextStyle(color: PdColors.primary))
              : const TextSpan(text: MeterTexts.logInOnComputer),
        ],
      ),
      style: style,
    );
  }
}
