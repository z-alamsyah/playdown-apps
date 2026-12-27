// T4 · Meters side panel of a folder workspace, live (MET-1…3). The live
// twin of `MetersPanel` (lib/screens/tablet_b/widgets/side_panels.dart, same
// layout, copied so the golden look is kept):
//
//   METERS · <COMPUTER>
//   CPU / RAM small rings                      (sys_sample, 2 s)
//   This session  240k · $0.42 + Context bar   (the session in front)
//   Claude · 5-hour 72 %, bar, "resets in … · weekly 41 %"
//   Top processes (long press → Stop, full access only)
//
// Readings run only while the panel is on screen. In mock mode (goldens)
// the providers return the design's numbers.
//
// Owner: W5-A (meters).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/mock/providers.dart' show computerProvider;
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/providers.dart' show computerViewOnlyProvider, computerViewProvider;
import '../../sessions/data/sessions.dart' show SessionKey, sessionsOfComputerProvider;
import '../data/meter_format.dart' show meterNa;
import '../data/meter_providers.dart';
import '../meter_texts.dart';
import 'meter_widgets.dart';

class LiveMetersPanel extends ConsumerStatefulWidget {
  const LiveMetersPanel({super.key, required this.computerId, this.sessionId});

  /// The computer that owns the folder.
  final String computerId;

  /// The session in front (focused pane's tab); null hides its numbers.
  final String? sessionId;

  @override
  ConsumerState<LiveMetersPanel> createState() => _LiveMetersPanelState();
}

class _LiveMetersPanelState extends ConsumerState<LiveMetersPanel> with MeterFlashState {
  /// Height of a CSS `line-height: normal` line box in the references
  /// (measured on T4: 12px -> 15, 12.5px -> 15, 13px -> 16).
  static double _lineBox(double fontSize) => (fontSize * 1.19).ceilToDouble();

  static Widget _box(double fontSize, Widget child) =>
      SizedBox(height: _lineBox(fontSize), child: Align(alignment: Alignment.centerLeft, child: child));

  /// `.mcard`: --elev, radius 16, padding 12 14, margin-bottom 8.
  static Widget _card(List<Widget> children) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(color: PdColors.elev, borderRadius: BorderRadius.circular(PdRadius.r16)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  );

  /// `.mcard h4` (13px semibold muted, margin-bottom 6) with an optional span.
  static Widget _h4(String title, [String? span]) {
    final st = PdText.meterTitle.copyWith(height: 1);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _box(
        13,
        Row(
          children: [
            Expanded(child: Text(title, style: st, maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (span != null) Text(span, style: st.copyWith(color: PdColors.text, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }

  String _header() {
    final id = widget.computerId;
    if (!ref.watch(metersLiveProvider)) {
      final c = ref.watch(computerProvider(id));
      return id == Mock.macbook.id || c == null ? Mock.metersPanelHeader : 'METERS · ${c.name.toUpperCase()}';
    }
    final name = _computerName();
    return name.isEmpty ? 'METERS' : 'METERS · ${name.toUpperCase()}';
  }

  /// The computer's name as the live lists know it ('' while unknown).
  String _computerName() {
    final id = widget.computerId;
    return ref.watch(sessionsOfComputerProvider(id))?.name ?? ref.watch(computerViewProvider(id))?.name ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.computerId;
    final live = ref.watch(metersLiveProvider);
    final sys = ref.watch(computerSysProvider(id));
    final limits = ref.watch(computerLimitsProvider(id));
    final procs = ref.watch(computerProcessesProvider(id));
    final sid = widget.sessionId;
    // The design's T4 always shows its session (mock mode, no id given).
    final session = sid == null
        ? (live ? null : SessionMeterView.fromMock())
        : ref.watch(sessionMeterViewProvider(SessionKey(id, sid)));
    final viewOnly = ref.watch(computerViewOnlyProvider(id));
    final canStop = live && !viewOnly && sys.online;
    final line = PdText.body.copyWith(fontSize: PdFontSize.s12_5, height: 1);
    final cap = PdText.where.copyWith(color: PdColors.text, height: 1);
    final small = PdText.small.copyWith(height: 1);
    final shown = live ? procs.rows : procs.rows.take(2).toList();
    Widget gauge(int? pct, String label) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PdRing(percent: pct ?? 0, small: true, valueText: pct == null ? meterNa : null),
        const SizedBox(height: 6),
        SizedBox(height: _lineBox(12.5), child: Center(child: Text(label, style: cap))),
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: MeterClock(
        tick: live,
        builder: (context, now) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
              child: _box(
                12,
                Text(_header(), style: PdText.panelHeader.copyWith(height: 1), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
            if (live) MeterOfflineBar(computer: id, at: sys.at, fetching: sys.fetching),
            ...MeterStill.all(live && !sys.online, [
              _card([
                if (sys.nothing)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(MeterTexts.computerOffline, style: PdText.small),
                  )
                else if (sys.playdownClosed)
                  // No frozen rings while Playdown is closed (W5V-1).
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(MeterTexts.playdownClosed(_computerName()), style: PdText.small),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [gauge(sys.cpu, 'CPU'), gauge(sys.ram, 'RAM')],
                    ),
                  ),
              ]),
              if (session == null)
                _card([
                  _h4(Mock.thisSession),
                  Text(MeterTexts.noSession, style: PdText.small),
                ])
              else if (!session.listed)
                _card([
                  _h4(Mock.thisSession),
                  Text(MeterTexts.sessionGone, style: PdText.small),
                ])
              else
                _card([
                  _h4(Mock.thisSession, session.shortLine),
                  if (session.contextPercent != null) ...[
                    _box(
                      12.5,
                      Row(
                        children: [
                          Expanded(child: Text(Mock.t4ContextLabel, style: line)),
                          Text(
                            '${session.contextPercent}%',
                            style: line.copyWith(color: pdMeterColor(session.contextPercent!)),
                          ),
                        ],
                      ),
                    ),
                    PdMeterBar(session.contextPercent!),
                  ],
                ]),
              _card([
                _h4(Mock.t4LimitTitle, limits.fiveHour == null ? null : '${limits.fiveHour!.percent}%'),
                if (limits.fiveHour != null)
                  // The h4 and .bar margins (6 + 6) collapse to 6 in the mockup.
                  PdMeterBar(limits.fiveHour!.percent, margin: const EdgeInsets.only(bottom: 2)),
                if (limits.fiveHour != null || limits.weekly != null)
                  _box(
                    12,
                    Text(
                      [
                        ?limits.fiveHour?.resets(now),
                        if (limits.weekly != null) '${Mock.weeklyLabel.toLowerCase()} ${limits.weekly!.percent}%',
                      ].join(' · '),
                      style: small,
                    ),
                  ),
                if (limits.note != null) Text(limits.note!, style: PdText.small),
              ]),
              _card([
                _h4(Mock.topProcesses),
                if (procs.playdownClosed)
                  Text(MeterTexts.playdownClosed(_computerName()), style: PdText.small)
                else if (!procs.supported)
                  Text(MeterTexts.macOsOnly, style: PdText.small)
                else if (procs.loading)
                  Text(MeterTexts.reading, style: PdText.small),
                for (var i = 0; i < shown.length; i++)
                  GestureDetector(
                    key: ValueKey(shown[i].key),
                    behavior: HitTestBehavior.opaque,
                    onLongPress: canStop && shown[i].stoppable
                        ? () => unawaited(confirmStopProcess(context, ref, computer: id, row: shown[i].row!, flash: flash))
                        : null,
                    // `.proc`: the value stays muted (`.proc .v` wins over `.t-warn`).
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        border: i == 0 ? null : const Border(top: BorderSide(color: PdColors.border)),
                      ),
                      child: _box(
                        12.5,
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                shown[i].name,
                                style: PdText.processName.copyWith(height: 1),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: PdSize.processValueWidth,
                              child: Text(
                                shown[i].percent == null ? meterNa : '${shown[i].percent}%',
                                textAlign: TextAlign.right,
                                style: PdText.where.copyWith(color: PdColors.muted, height: 1),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (flashText != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(flashText!, style: PdText.small),
                  ),
              ]),
            ]),
          ],
        ),
      ),
    );
  }
}
