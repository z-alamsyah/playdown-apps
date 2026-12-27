// P5b · Session meters, live (MET-1…3). A drop-in for P5bScreen
// (lib/screens/phone_b/p5b.dart, same constructor and layout, copied so the
// golden look is kept) that reads the meter providers:
//
//   * the computer card: small CPU / RAM rings, "More" → P7b;
//   * Top processes, closed until tapped (meter_processes.dart);
//   * "This session": tokens (`meta.tok`), cost (`meta.cost`), running
//     (`meta.t0`, else the running workflow's time), "Context used N %"
//     (only with `meta.ctx`, S-D10), the agents line (`wfs` / `bg`); a
//     terminal reads its status line (`agent_meters`);
//   * Claude limits: 5-hour + Weekly, "resets in …" counting down.
//
// Route: /session/:cid/:sid/meters. In mock mode (goldens) the providers
// return the design's numbers.
//
// Owner: W5-A (meters).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/mock/providers.dart' show computerProvider, sessionProvider;
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/providers.dart' show computerViewOnlyProvider;
import '../../sessions/data/sessions.dart' show SessionKey, liveSessionProvider, sessionsOfComputerProvider;
import '../data/meter_format.dart' show meterNa;
import '../data/meter_providers.dart';
import '../meter_texts.dart';
import 'meter_processes.dart';
import 'meter_widgets.dart';

class P5bLiveScreen extends ConsumerWidget {
  const P5bLiveScreen({super.key, this.sessionId = 'wave-2-build', this.computerId});

  final String sessionId;

  /// The computer the session runs on (route identity). Null in goldens.
  final String? computerId;

  void _back(BuildContext context) {
    final r = GoRouter.maybeOf(context);
    if (r == null) {
      Navigator.of(context).maybePop();
    } else if (r.canPop()) {
      r.pop();
    } else {
      final cid = computerId;
      r.go(cid == null ? Routes.session(sessionId) : Routes.sessionOf(cid, sessionId));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metersLive = ref.watch(metersLiveProvider);
    final session = ref.watch(sessionProvider(sessionId));
    final cid = computerId;
    final live = cid == null ? null : ref.watch(liveSessionProvider(SessionKey(cid, sessionId)));
    final liveComputer = cid == null ? null : ref.watch(sessionsOfComputerProvider(cid));
    final onComputer = cid ?? session?.computerId ?? Mock.macbook.id;
    final mockComputer = ref.watch(computerProvider(onComputer));
    final computerName = liveComputer?.name ?? mockComputer?.name ?? (cid == null ? Mock.macbook.name : '');
    final subtitle = live != null
        ? '${live.name} · ${liveComputer?.name ?? live.computerName}'
        : session == null
        ? (cid == null ? Mock.metersSubtitle : computerName)
        : '${session.title} · $computerName';

    final key = SessionKey(onComputer, sessionId);
    final m = ref.watch(sessionMeterViewProvider(key));
    final sys = ref.watch(computerSysProvider(onComputer));
    final limits = ref.watch(computerLimitsProvider(onComputer));
    final pad = MediaQuery.paddingOf(context);

    return Scaffold(
      backgroundColor: PdColors.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: pad.top),
          PdAppBar(onBack: () => _back(context), title: Mock.metersTitle, subtitle: [subtitle], large: false),
          Expanded(
            child: MeterClock(
              tick: metersLive,
              builder: (context, now) => ListView(
                // .scroll padding 0 12, padding-top 4.
                padding: EdgeInsets.fromLTRB(PdSpace.s12, PdSpace.s4, PdSpace.s12, PdSpace.s12),
                children: [
                  if (metersLive) MeterOfflineBar(computer: onComputer, at: sys.at, fetching: sys.fetching),
                  ...MeterStill.all(metersLive && !sys.online, [
                    _MeterCard(
                      title: computerName,
                      trailing: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => GoRouter.maybeOf(context)?.push('/computers/$onComputer?tab=meters'),
                        child: Text(
                          Mock.more,
                          style: _small.copyWith(color: PdColors.primary, fontWeight: FontWeight.w500),
                        ),
                      ),
                      children: [
                        if (sys.nothing)
                          Text(MeterTexts.computerOffline, style: _small)
                        else if (sys.playdownClosed)
                          // No frozen rings while Playdown is closed (W5V-1).
                          Text(MeterTexts.playdownClosed(computerName), style: _small)
                        else
                          PdRings(
                            children: [
                              _SmallGauge(percent: sys.cpu, caption: 'CPU'),
                              _SmallGauge(percent: sys.ram, caption: 'RAM'),
                            ],
                          ),
                      ],
                    ),
                    MeterProcessesCard(
                      computerId: onComputer,
                      computerName: computerName,
                      canStop: metersLive && sys.online && !ref.watch(computerViewOnlyProvider(onComputer)),
                    ),
                    _MeterCard(
                      title: Mock.thisSession,
                      children: [
                        if (!m.listed)
                          Text(sys.online ? MeterTexts.sessionGone : MeterTexts.computerOffline, style: _small)
                        else ...[
                          _StatTiles(
                            tiles: [
                              (m.tokens, Mock.statLabels[0]),
                              (m.cost, Mock.statLabels[1]),
                              (m.running(now), Mock.statLabels[2]),
                            ],
                          ),
                          if (m.contextPercent != null) ...[
                            _MeterLine(
                              label: Mock.contextUsedLabel,
                              value: '${m.contextPercent}%',
                              valueStyle: _line.copyWith(color: pdMeterColor(m.contextPercent!)),
                            ),
                            PdMeterBar(m.contextPercent!),
                          ],
                          if (m.agentsLine != null)
                            // margin-top 6 collapses with the bar's margin-bottom 2.
                            Padding(
                              padding: const EdgeInsets.only(top: PdSpace.s4),
                              child: Text(m.agentsLine!, style: _small.copyWith(height: 15 / 12)),
                            ),
                        ],
                      ],
                    ),
                    _MeterCard(
                      title: Mock.claudeLimitsTitle,
                      children: [
                        if (limits.note != null) Text(limits.note!, style: _small),
                        if (limits.fiveHour != null) ...[
                          _MeterLine(
                            label: Mock.fiveHourLabel,
                            value: ['${limits.fiveHour!.percent}%', ?limits.fiveHour!.resets(now)].join(' · '),
                            valueStyle: _small,
                          ),
                          PdMeterBar(limits.fiveHour!.percent),
                        ],
                        if (limits.weekly != null) ...[
                          // margin-top 8 collapses with the bar's margin-bottom 2.
                          if (limits.fiveHour != null) const SizedBox(height: PdSpace.s6),
                          _MeterLine(label: Mock.weeklyLabel, value: '${limits.weekly!.percent}%', valueStyle: _small),
                          PdMeterBar(limits.weekly!.percent),
                        ],
                      ],
                    ),
                  ]),
                ],
              ),
            ),
          ),
          SizedBox(height: pad.bottom),
        ],
      ),
    );
  }
}

// Line boxes as the browser draws them (SF `line-height: normal`, rounded):
// 13px h4 → 16, 13.5px line → 16, 12px .small → 14, stat value 20px → 26
// with the label line 15 (the label sits on the tile's 16px strut).
TextStyle get _line => PdText.body.copyWith(fontSize: PdFontSize.s13_5, height: 16 / 13.5);
TextStyle get _small => PdText.small.copyWith(height: 14 / 12);

/// A small ring with its caption ([PdRingGauge] with "n/a" while unknown).
class _SmallGauge extends StatelessWidget {
  const _SmallGauge({required this.percent, required this.caption});

  final int? percent;
  final String caption;

  @override
  Widget build(BuildContext context) {
    if (percent != null) return PdRingGauge(percent: percent!, small: true, caption: caption);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const PdRing(percent: 0, small: true, valueText: meterNa),
        const SizedBox(height: PdSpace.s6),
        Text(caption, style: PdText.where.copyWith(color: PdColors.text), textAlign: TextAlign.center),
      ],
    );
  }
}

/// `.mcard` with its `h4` (13px 600 muted, margin-bottom 6) and an optional
/// right part ("More").
class _MeterCard extends StatelessWidget {
  const _MeterCard({required this.title, this.trailing, required this.children});

  final String title;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: PdSpace.s8),
    padding: const EdgeInsets.symmetric(horizontal: PdSpace.s14, vertical: PdSpace.s12),
    decoration: BoxDecoration(color: PdColors.elev, borderRadius: BorderRadius.circular(PdRadius.r16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          // 16px line + margin 6, drawn as an 18px line + 4 so the glyphs
          // sit where the browser puts them.
          padding: const EdgeInsets.only(bottom: PdSpace.s4),
          child: Row(
            children: [
              Expanded(child: Text(title, style: PdText.meterTitle.copyWith(height: 18 / 13))),
              ?trailing,
            ],
          ),
        ),
        ...children,
      ],
    ),
  );
}

/// `.stat` inside the card (padding 4 0 6, tiles on --highest).
class _StatTiles extends StatelessWidget {
  const _StatTiles({required this.tiles});

  final List<(String, String)> tiles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: PdSpace.s4, bottom: PdSpace.s6),
    child: Row(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: PdSpace.s8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12, vertical: PdSpace.s10),
              decoration: BoxDecoration(color: PdColors.highest, borderRadius: BorderRadius.circular(PdRadius.r12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Transform.translate(
                    offset: const Offset(0, -1),
                    child: Text(tiles[i].$1, style: PdText.statValue.copyWith(height: 26 / 20), maxLines: 1),
                  ),
                  Text(tiles[i].$2, style: PdText.statLabel.copyWith(height: 15 / 12), maxLines: 1),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// "label ........ value" above a meter bar (13.5px row).
class _MeterLine extends StatelessWidget {
  const _MeterLine({required this.label, required this.value, required this.valueStyle});

  final String label;
  final String value;
  final TextStyle valueStyle;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Expanded(child: Text(label, style: _line)),
      Text(value, style: valueStyle),
    ],
  );
}
