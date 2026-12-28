// Settings > Resource usage: CPU, memory and network of this app over the
// last hour, day or week, on screen and in the background. The phone opens it
// as a page; the tablet shows [UsageSection] as one of its sections.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../screens/phone_c/widgets/common.dart' show PcPage;
import '../../../ui/chrome/chrome.dart';
import '../../housekeeping/ui/storage_page.dart' show storageSize;
import '../../settings/ui/settings_widgets.dart' show settingsBack;
import '../data/usage_recorder.dart';
import '../data/usage_view.dart';
import 'usage_chart.dart';

abstract final class UsageTexts {
  static const title = 'Resource usage';
  static const sub = 'CPU, memory and network of this app';
  static const front = 'On screen';
  static const back = 'Background';
  static const cpu = 'CPU time';
  static const memory = 'Memory';
  static const network = 'Network';
  static const empty = 'Nothing noted yet. Look again in a minute.';
  static const browser = 'Pages open in the browser are not in CPU and memory.';
}

/// "0.4 s", "12 s", "3 min 12 s", "1 h 20 min", "2 d 3 h".
String usageTime(double ms) {
  if (ms <= 0) return '0 s';
  final s = ms / 1000;
  if (s < 0.1) return '< 0.1 s';
  if (s < 9.95) return '${s.toStringAsFixed(s == s.roundToDouble() ? 0 : 1)} s';
  String two(int a, String x, int b, String y) => b == 0 ? '$a $x' : '$a $x $b $y';
  final n = s.round();
  if (n < 60) return '$n s';
  if (n < 3600) return two(n ~/ 60, 'min', n % 60, 's');
  final m = n ~/ 60;
  if (m < 1440) return two(m ~/ 60, 'h', m % 60, 'min');
  return two(m ~/ 1440, 'd', m % 1440 ~/ 60, 'h');
}

String usagePercent(double p) => p > 0 && p < 0.1 ? '< 0.1%' : '${p.toStringAsFixed(p < 9.95 ? 1 : 0)}%';

String _size(double n) => storageSize(n.round());

final usageViewProvider = FutureProvider.autoDispose.family<UsageView?, UsageRange>((ref, range) async {
  final r = ref.watch(usageRecorderProvider);
  if (r == null) return null;
  // Each new reading while the page is open.
  r.addListener(ref.invalidateSelf);
  ref.onDispose(() => r.removeListener(ref.invalidateSelf));
  final now = r.clock.now();
  return UsageView.of(range, await r.since(UsageView.from(range, now)), now);
});

class UsageSection extends ConsumerStatefulWidget {
  const UsageSection({super.key, this.tablet = false});

  final bool tablet;

  @override
  ConsumerState<UsageSection> createState() => _UsageSectionState();
}

class _UsageSectionState extends ConsumerState<UsageSection> {
  UsageRange _range = UsageRange.hour;
  DateTime? _picked; // the start of a step, the same in every chart
  UsageView? _shown;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(usageRecorderProvider)?.read());
  }

  static String _two(int n) => '$n'.padLeft(2, '0');
  static String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';
  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  static String _span(UsageRange range, UsageStep s) =>
      '${range == UsageRange.week ? '${_days[s.start.weekday - 1]} ' : ''}${_clock(s.start)}–${_clock(s.end)}';

  static String _edge(UsageRange range, DateTime t) => range == UsageRange.week ? '${_days[t.weekday - 1]} ${t.day}' : _clock(t);

  @override
  Widget build(BuildContext context) {
    final side = widget.tablet ? 0.0 : PdSpace.s16;
    final pad = EdgeInsets.fromLTRB(side, 0, PdSpace.s16, 0);
    final got = ref.watch(usageViewProvider(_range)).value;
    if (got != null) _shown = got;
    // While another range is read the one before stays.
    final v = _shown;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.tablet) PdSettingsHeader(UsageTexts.title, padding: EdgeInsets.fromLTRB(side, PdSpace.s16, PdSpace.s16, PdSpace.s6)),
        Padding(
          padding: EdgeInsets.fromLTRB(side, PdSpace.s8, PdSpace.s16, PdSpace.s12),
          child: PdSegmented(
            small: true,
            segments: [for (final r in UsageRange.values) PdSegment(r.label)],
            selected: _range.index,
            onChanged: (i) => setState(() {
              _range = UsageRange.values[i];
              _picked = null;
            }),
          ),
        ),
        if (v != null && v.isEmpty)
          Padding(padding: pad, child: Text(UsageTexts.empty, style: PdText.small))
        else if (v != null) ...[
          Padding(
            padding: pad,
            child: Wrap(
              spacing: PdSpace.s16,
              runSpacing: PdSpace.s4,
              children: [
                _Key(UsageColors.front, '${UsageTexts.front} ${usageTime(v.front.time)}'),
                _Key(UsageColors.back, '${UsageTexts.back} ${usageTime(v.back.time)}'),
              ],
            ),
          ),
          _chart(
            v,
            pad,
            UsageTexts.cpu,
            unit: 60,
            scale: 1000,
            bar: (s) => (s.front.cpu, s.back.cpu),
            format: usageTime,
            total: (p) => '${usageTime(p.cpu)} · ${usagePercent(p.percent)} of a core',
          ),
          _chart(
            v,
            pad,
            UsageTexts.memory,
            unit: 1024,
            // Memory does not add up: the most in the step, where it was.
            bar: (s) => s.front.peak >= s.back.peak ? (s.front.peak.toDouble(), 0) : (0, s.back.peak.toDouble()),
            format: _size,
            total: (p) => p.peak == 0 ? '–' : 'up to ${storageSize(p.peak)}${p.mem == 0 ? '' : ' · average ${storageSize(p.mem)}'}',
          ),
          if (v.network)
            _chart(
              v,
              pad,
              UsageTexts.network,
              unit: 1024,
              bar: (s) => (s.front.net, s.back.net),
              format: _size,
              total: (p) => '${_size(p.rx)} received · ${_size(p.tx)} sent',
            ),
          Padding(
            padding: pad.copyWith(top: PdSpace.s16, bottom: PdSpace.s16),
            child: Text(UsageTexts.browser, style: PdText.small),
          ),
        ],
      ],
    );
  }

  Widget _chart(
    UsageView v,
    EdgeInsets pad,
    String title, {
    required double unit,
    double scale = 1,
    required (double, double) Function(UsageStep s) bar,
    required String Function(double n) format,
    required String Function(UsagePart p) total,
  }) {
    final bars = [for (final s in v.steps) bar(s)];
    var most = 0.0;
    for (final (a, b) in bars) {
      if (a + b > most) most = a + b;
    }
    final top = niceTop(most / scale, unit: unit) * scale;
    final at = _picked == null ? -1 : v.steps.indexWhere((s) => s.start == _picked);
    final picked = at < 0 ? null : v.steps[at];
    String read(double n, String where) => '$where ${format(n)}';
    final now = picked == null
        ? null
        : [
            if (bars[at].$1 > 0) read(bars[at].$1, UsageTexts.front.toLowerCase()),
            if (bars[at].$2 > 0) read(bars[at].$2, UsageTexts.back.toLowerCase()),
          ];
    final parts = [
      (UsageColors.front, UsageTexts.front, v.front),
      (UsageColors.back, UsageTexts.back, v.back),
    ].where((p) => p.$3.time > 0);
    return Padding(
      padding: pad.copyWith(top: PdSpace.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: PdText.body.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: PdSpace.s4),
          for (final (c, name, p) in parts) _Key(c, '$name: ${total(p)}'),
          const SizedBox(height: PdSpace.s8),
          UsageBars(
            key: ValueKey('usage-$title'),
            bars: bars,
            top: top,
            topLabel: now == null ? format(top) : '${_span(v.range, picked!)}: ${now.isEmpty ? 'nothing' : now.join(', ')}',
            times: (
              _edge(v.range, v.steps.first.start),
              _edge(v.range, v.steps[v.steps.length ~/ 2].start),
              v.range == UsageRange.week ? 'Today' : 'Now',
            ),
            picked: picked == null ? null : at,
            onPick: (i) => setState(() => _picked = i == null ? null : v.steps[i].start),
            label: '$title, ${v.range.label}. ${[for (final (_, name, p) in parts) '$name: ${total(p)}'].join('. ')}',
          ),
        ],
      ),
    );
  }
}

/// A colour and what it stands for.
class _Key extends StatelessWidget {
  const _Key(this.color, this.text);

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
      ),
      const SizedBox(width: PdSpace.s6),
      Flexible(child: Text(text, style: PdText.small)),
    ],
  );
}

class UsagePage extends StatelessWidget {
  const UsagePage({super.key});

  @override
  Widget build(BuildContext context) => PcPage(
    content: [
      PdAppBar(onBack: () => settingsBack(context), title: UsageTexts.title),
      Expanded(
        child: ListView(
          key: const ValueKey('usage-list'),
          padding: const EdgeInsets.only(bottom: 10),
          children: const [UsageSection()],
        ),
      ),
    ],
  );
}
